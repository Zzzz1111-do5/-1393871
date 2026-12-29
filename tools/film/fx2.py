"""第二部片子的合成：底图（整张渲的，或者底板 + 小块）→ 霾、尘、烟、炮口焰、弹着、曳光、热浪、瞄准镜、调色。
特效全部由 battle.py 的时间表推出来：同一辆车烧的烟，在哪个镜头里都在同一个地方、烧了一样久。
FILM=… python fx2.py s05 [--frames "[…]"] [--jpg] [--src 目录] [--out 目录] [--w 1920] [--th 2]"""
import bpy, sys, os, json, math, time; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np, cv2, numba as nb
import comp, fx, volren as V, battle as B, shots2
from comp import *; from comp import _haze
from fx import (glowball, ldir, FIREBALL, GUNFIRE, SOOT, SAND, SAND2, hzc, blow, spindrift, crestline, motes, starglint, noise2, font, Pen, wob, world, dustlit, _warp)
from battle import UN, EV, ap, sm, land
from world import WIND, SUN, yc, hc
F = os.environ["FILM"]; DUSTC = (0.60, 0.475, 0.335); LAKEC = (0.52, 0.43, 0.33); BLACK = (0.033, 0.030, 0.028); WHITE = (0.74, 0.74, 0.73)
WN = np.array(WIND, float); WS = float(np.hypot(*WN[:2])); WR = np.array([[WN[0]/WS, -WN[1]/WS, 0], [WN[1]/WS, WN[0]/WS, 0], [0, 0, 1.0]])      # 把模拟的 +x 转到下风方向
def R2(a): c, s = math.cos(a), math.sin(a); return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1.0]])

# ================================================================ 读底图
def fixdepth(M, Z=None):
    """灌木的叶子半透明，渲出来的距离是一片远近乱跳的麻点（尘雾就盖错了地方）。麻点密的那一片：有 Z 层就用 Z（每个像素不是叶子就是背景），没有就整丛按根部地面的距离算"""
    L = np.log(np.maximum(M*MF, 0.5)).astype(np.float32); s = (np.abs(L-cv2.medianBlur(L, 3)) > 0.06).astype(np.float32); R = (cv2.boxFilter(s, -1, (7, 7)) > 0.30).astype(np.uint8)
    if not R.any(): return M
    R = cv2.dilate(R, np.ones((5, 5), np.uint8))
    if Z is not None: return np.where(R > 0, np.clip(np.nan_to_num(Z, posinf=MF)/MF, 0, 1), M).astype(np.float32)
    n, lab, st, _ = cv2.connectedComponentsWithStats(R); O = M.copy(); H = M.shape[0]
    for i in range(1, n):
        x, y, w, h, _a = st[i]; b = M[min(H, y+h+1):min(H, y+h+4), x+w//4:x+w-w//4+1]; k = lab[y:y+h, x:x+w] == i; O[y:y+h, x:x+w][k] = np.median(b) if b.size else np.percentile(M[y:y+h, x:x+w][k], 60)
    return O.astype(np.float32)
def exr(p, z=False):
    import OpenEXR; q = {}; N = [None]*3; Z = None
    for part in OpenEXR.File(p).parts:
        for k, c in part.channels.items():
            if "ombined" in k: q["C"] = np.nan_to_num(c.pixels[..., :3].astype(np.float32))
            elif "Mist" in k: q["M"] = c.pixels.astype(np.float32)
            elif "Depth" in k: Z = c.pixels.astype(np.float32)
            elif "Normal." in k: N["XYZ".index(k[-1])] = c.pixels.astype(np.float32)
            elif "Diffuse Color" in k: q["A"] = np.nan_to_num(c.pixels[..., :3].astype(np.float32))
    if z: q["M0"] = q["M"].copy()
    q["M"] = fixdepth(q["M"], Z); q["N"] = np.nan_to_num(np.stack(N, -1)); q.update(Z=np.clip(np.nan_to_num(Z, posinf=MF)/MF, 0, 1).astype(np.float32)) if z and Z is not None else None; return q
_pl = {}; _last = []
def base(S, src, i, w, h):
    """第 i 帧的底图四层；锁定机位的：底板 + 小块贴上去，再按镜头转动取景"""
    jp = f"{src}/{i:04d}.json"
    if not os.path.exists(jp): q = exr(f"{src}/{i:04d}.exr"); return q
    J = json.load(open(jp))
    if "bg" in J:
        import reproj; a, b = J["bg"]
        for k in list(_pl):
            if k not in ((src, a), (src, b)): _pl.pop(k)
        for k in (a, b):
            if (src, k) not in _pl: _pl[(src, k)] = exr(f"{src}/bg{k:04d}.exr", True)
        P = _pl[(src, a)] if a == b else reproj.between(_pl[(src, a)], _pl[(src, b)], *[reproj.mid(S, q/FPS, FPS, S.shutter) for q in (a, b, i)], (i-a)/(b-a))
        if a != b: P = reproj.smear(P, S, i, a, b, FPS, S.shutter)
    else:
        k = J["plate"]
        if (src, k) not in _pl: _pl.clear(); _pl[(src, k)] = exr(f"{src}/plate{k}.exr")
        P = _pl[(src, k)]
    if J.get("same") is not None and _last and _last[0] == (src, J["same"]): q = _last[1]; Hp, Wp = q["M"].shape
    else: q = {n: a.copy() for n, a in P.items()}; Hp, Wp = q["M"].shape
    if J.get("same") is not None and not (_last and _last[0] == (src, J["same"])): J["rects"] = json.load(open(f"{src}/{J['same']:04d}.json"))["rects"]; i0 = J["same"]
    else: i0 = i
    for j, (x0, y0, x1, y1) in enumerate(J["rects"]):
        p = f"{src}/{i0:04d}_{j}.exr"
        if not os.path.exists(p): continue
        c = exr(p); ch, cw = c["M"].shape; ch, cw = min(ch, Hp-y0), min(cw, Wp-x0); c = {n_: a_[:ch, :cw] for n_, a_ in c.items()}; sl = (slice(y0, y0+ch), slice(x0, x0+cw)); o = q["C"][sl]; d = np.abs(c["C"]-o).mean(-1)/(o.mean(-1)+0.02); dz = (np.abs(c["M"]-q["M"][sl]) > 0.004*q["M"][sl]+1e-6).astype(np.float32); d = np.maximum(cv2.GaussianBlur(d, (0, 0), 1.6), 0.9*dz); w_ = cv2.GaussianBlur(cv2.dilate(ss(d, 0.035, 0.10).astype(np.float32), np.ones((5, 5), np.uint8)), (0, 0), 2.0); e = np.ones((ch, cw), np.float32); n = min(90, cw//4, ch//4) if "bg" in J else 8
        for a, on in ((0, y0 > 0), (1, y1 < Hp), (2, x0 > 0), (3, x1 < Wp)):
            if on: t = np.clip(np.arange(cw if a > 1 else ch)/n, 0, 1); t = t[::-1] if a in (1, 3) else t; e *= (t[None] if a > 1 else t[:, None]).astype(np.float32)
        if "bg" in J: w_ = np.maximum(w_*e, cv2.GaussianBlur(cv2.dilate((c["M"] < 0.5*q["M"][sl]).astype(np.float32), np.ones((9, 9), np.uint8)), (0, 0), 2.5)); e = 1.0      # 推算背景的镜头：飞机、车本身硬贴，四周的地面宽宽地化开，看不出方框
        w_ = (np.clip(w_*1.15, 0, 1)*e)[..., None]; q["C"][sl] = o*(1-w_)+c["C"]*w_; b = w_[..., 0] > 0.5
        for n_ in ("M", "N", "A"): r = q[n_][sl]; r[b] = c[n_][b]
    if "bg" in J: return q
    if J.get("same") is None: _last[:] = [(src, i), q]
    M, ln, W0, H0, _ = S.plates(w, h)[k]; Mt, lt = S.cam(i/FPS); A = np.linalg.inv(np.array(M)[:3, :3])@np.array(Mt)[:3, :3]; tx = 18.0/lt; ty = tx*h/w; X, Y = np.meshgrid(((np.arange(w)+0.5)/w*2-1)*tx, (1-(np.arange(h)+0.5)/h*2)*ty); d = np.stack([X, Y, -np.ones_like(X)], -1)@A.T; px = 18.0/ln; u = ((d[..., 0]/-d[..., 2]/px*0.5+0.5)*Wp-0.5).astype(np.float32); v = ((0.5-d[..., 1]/-d[..., 2]/(px*Hp/Wp)*0.5)*Hp-0.5).astype(np.float32)
    return {n: np.maximum(cv2.remap(a, u, v, cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE), 0) if n == "C" else cv2.remap(a, u, v, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE) for n, a in q.items()}

# ================================================================ 尘
def smooth2(X, Y, fn, st):
    """fn(x, y) 在格子上很平滑：先在粗一点的格子上算，再插值回来（离路多远、地面多高都用不着逐点算）"""
    nx, ny = max(3, int(math.ceil((X[-1]-X[0])/st))+1), max(3, int(math.ceil((Y[-1]-Y[0])/st))+1); xc, yc_ = np.linspace(X[0], X[-1], nx), np.linspace(Y[0], Y[-1], ny); gx, gy = np.meshgrid(xc, yc_); f = [np.asarray(a, np.float32).reshape(gx.shape) for a in fn(gx, gy)]; mx, my = np.meshgrid(((X-X[0])/(xc[1]-xc[0])).astype(np.float32), ((Y-Y[0])/(yc_[1]-yc_[0])).astype(np.float32)); return [cv2.remap(a, mx, my, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE) for a in f]
def dust(c, u, T, kind=None, dens=1.0, h=None):
    """车后面的扬尘：近处用细模拟（四十米），远处用两百米长的尘带；停了以后尘继续被风带走、慢慢散"""
    legs = [l for l in u.legs if l[0] <= T]
    for li, (T0, path, d) in enumerate(legs[-2:]):
        t1 = u.legs[u.legs.index((T0, path, d))+1][0] if u.legs.index((T0, path, d))+1 < len(u.legs) else 1e9; Tn = min(T, t1)
        if u.dead and u.dead[1] != "x": Tn = min(Tn, max(u.dead[0], T0)+2)
        ts = Tn; v = d.vel(ts)       # 最近一次还在走的时刻
        while abs(v) < 0.6 and ts > Tn-45 and ts > T0-1: ts -= 0.5; v = d.vel(ts)
        if abs(v) < 0.6: continue
        dl = T-ts; vv = [abs(d.vel(x)) for x in np.linspace(ts-6, ts, 7)]; sp = max(vv)
        if sp < 1.0: continue
        fade = math.exp(-dl/8.0)*min(1.0, (sp/7.5)**1.5)*dens
        if fade < 0.03: continue
        p0, a0 = path.at(d(ts)); sg = 1.0 if v > 0 else -1.0; D = np.linalg.norm(np.array([*p0, 0])-c.ro); near = D < 150 if kind is None else kind == "trail"
        # 开了多久：起步以前后面没有尘
        st = ts
        while st > ts-60 and abs(d.vel(st)) > 0.4: st -= 0.5
        run = abs(d(ts)-d(st)) if st > ts-60 else 1e3
        name = "trail" if near else "ribbon"; S = sim(name); q = S.at((T*24+u.seed*17) if near else (T*20+u.seed*31), loop=24 if near else 40); L, Wd, g = (43.0, 13.0, h or max(0.24, D*0.0022)) if near else (205.0, 30.0, h or max(0.75, min(D*0.0007, 1.7)))
        f = np.array([math.cos(a0), math.sin(a0), 0])*sg; lf = np.array([-f[1], f[0], 0]); X = np.arange(-min(L, run+4), 6.0, g); Y = np.arange(-Wd, Wd+g, g)
        if len(X) < 4: continue
        gx, gy = np.meshgrid(X, Y); dr = WN*dl*0.75; W2 = lambda a, b: (p0[0]+f[0]*a+lf[0]*b, p0[1]+f[1]*a+lf[1]*b); pu, pv = smooth2(X, Y, lambda a, b: path.project(*[q_.ravel() for q_ in W2(a, b)], 1e6)[:2], max(1.2, g*3.2)); U = (pu-d(ts))*sg; Vv = pv*sg; vr = max(3.0, sp-float(WN@f)); cross = float(WN@lf); Vv = Vv-(cross-(0.9 if near else 1.0)*vr/(9.0 if near else 13.0))*np.clip(-U-3, 0, 1e9)/vr*0.8; Z0 = smooth2(X, Y, lambda a, b: [land()(W2(a, b)[0]+dr[0], W2(a, b)[1]+dr[1])], max(0.6, g*2.0))[0]; zb = float(Z0.min())-0.4; zs = np.arange(zb, float(Z0.max())+(9.5 if near else 18), g); od = np.zeros((len(zs), len(Y), len(X)), np.float32); om = np.zeros_like(od); _warp(q["d"], q["m"], U.astype(np.float32), Vv.astype(np.float32), Z0, zs.astype(np.float32), np.asarray(S.lo, float), S.h, od, om)
        w = ss(Wd-np.abs(gy), 0.2, 0.35*Wd)*ss(gx-X[0], 0.0, 0.18*(X[-1]-X[0]))*ss(run+U, 0.0, 6.0)
        if not near and D < 400: w = w*ss(-U, 26, 44)       # 近处那一段由细模拟画
        od *= w.astype(np.float32)[None]; R = np.stack([f, lf, [0, 0, 1.0]], 1); s1 = float(land().mask(np.array([p0[0]]), np.array([p0[1]]))[0][0]); col = np.array(LAKEC)*(1-s1)+np.array(DUSTC)*s1
        c.vol(dict(d=od, f=None, m=None, lo=np.array([X[0]-g/2, Y[0]-g/2, zb-g/2]), h=g), (p0[0]+dr[0], p0[1]+dr[1], 0.0), R, (0.36 if near else 0.16)*fade, col, shadow=0.55, step=1.0, g=0.55)
        if near and run > 40 and sp > 5: dust(c, u, T, "ribbon", dens*0.8)
        if li == 0 and len(legs) > 1 and T-t1 > 25: continue

# ================================================================ 火花、舱口喷火、冲击尘环
_sp = {}; SDT = 1/240
HOT = np.array([[1.00, 0.84, 0.58, 46.0], [1.00, 0.66, 0.28, 27.0], [1.00, 0.45, 0.12, 14.0], [1.00, 0.28, 0.05, 6.5], [0.92, 0.16, 0.02, 1.9], [0.7, 0.10, 0.02, 0.0]])      # 烧红的碎屑一路冷下来：白 → 黄 → 橙 → 暗红
def _fly(key, make):
    """一群碎屑从头到尾的轨迹：重力、空气阻力（越小停得越快）、碰地弹起来。只算一次，按 1/240 秒存着"""
    if key in _sp: return _sp[key]
    p, v, s, L, b, dur = make(); n = len(p); N = int(dur/SDT)+2; P = np.empty((N, n, 3), np.float32); G = np.ones((N, n), np.float32); kd = np.clip(0.010*(0.006/s)**0.9, 0.0025, 0.035); p = p.copy(); v = v.copy(); g = np.ones(n); r = np.random.RandomState(n); z = land()(p[:, 0], p[:, 1]).astype(float); w = np.array([WN[0], WN[1], 0.0])
    for i in range(N):
        P[i] = p; G[i] = g; on = i*SDT >= b
        if i % 6 == 0: z = land()(p[:, 0], p[:, 1]).astype(float)
        q = v-w; v = v+on[:, None]*(-(kd*np.linalg.norm(q, axis=1))[:, None]*q+np.array([0, 0, -9.8]))*SDT; p = p+on[:, None]*v*SDT; h = on & (p[:, 2] < z+0.01) & (v[:, 2] < 0)
        if h.any(): m = int(h.sum()); p[h, 2] = z[h]+0.012; v[h, 2] *= -(0.18+0.34*r.rand(m)); v[h, :2] = v[h, :2]*(0.35+0.4*r.rand(m))[:, None]+r.randn(m, 2)*0.12*np.abs(v[h, 2])[:, None]; g[h] *= 0.72
    _sp[key] = (P, G, s, L, b); return _sp[key]
def late_fine(c, f): c.fine = getattr(c, "fine", []); c.fine.append(f)      # 等烟画完再画，不然被烟盖住
def hot(c, t, key, make, inten=1.0, wk=1.0):
    """把飞着的碎屑按快门画成一道道亮线（一帧里拆成五小段，弹起来的地方是折的）"""
    P, G, s, L, b = _fly(key, make); N = len(P); i1 = int(round(t/SDT))
    if t < 0 or i1 < 1 or i1 > N-1: return
    if comp.FINE[0]:      # 单张大图：一粒一条细弧线，不是一截截粗棍
        a = i1*SDT-b; ok = (a > 0) & (a < L)
        if not ok.any(): return
        r = np.random.RandomState(len(s)+i1); x = np.clip(a[ok]/L[ok], 0, 1)**0.85; j = x*(len(HOT)-1.001); I = np.interp(j, np.arange(len(HOT)), HOT[:, 3])*G[i1][ok]*inten*0.62*(0.16+1.1*r.rand(int(ok.sum()))**2.2); wd = s[ok]*wk*0.40*(0.55+0.45*(1-x)); Q = [P[k][ok].astype(float) for k in np.linspace(max(0, i1-9), i1, 10).round().astype(int)]; T_ = np.clip(1.05-1.15*x, 0, 1)
        late_fine(c, lambda: (fineline(c, Q, wd, I, T_, (1.0, 0.86, 0.60)), forks(c, Q, np.where((T_ > 0.45) & (r.rand(len(T_)) < 0.035))[0], r, wd, I, T_, (1.0, 0.86, 0.60)))); return
    for i in range(max(1, i1-4), i1+1):
        a = i*SDT-b; ok = (a > 0) & (a < L)
        if not ok.any(): continue
        x = np.clip(a[ok]/L[ok], 0, 1)**0.85*(len(HOT)-1.001); j = x.astype(int); f = (x-j)[:, None]; H_ = HOT[j]*(1-f)+HOT[j+1]*f; c.lines(P[i-1][ok], P[i][ok], H_[:, :3], s[ok]*wk*(0.55+0.45*(1-a[ok]/L[ok])), H_[:, 3]*G[i][ok]*inten, fade=(1.0, 1.0), bias=0.12)
def cone(r, n, ax, spread, lo, hi, pw):
    ax = np.asarray(ax, float); ax = ax/np.linalg.norm(ax); a = np.cross(ax, [0, 0, 1.0] if abs(ax[2]) < 0.9 else [1.0, 0, 0]); a /= np.linalg.norm(a); b = np.cross(ax, a); th = np.abs(r.normal(0, spread, n)); ph = r.uniform(0, 2*math.pi, n); d = np.cos(th)[:, None]*ax+(np.sin(th)*np.cos(ph))[:, None]*a+(np.sin(th)*np.sin(ph))[:, None]*b; return d*(lo+(hi-lo)*r.rand(n)**pw)[:, None]
def spall(c, T, t0, p, nrm, inc, seed, k=1.0, wk=1.0, vel=(0, 0, 0), inten=1.0):
    """穿甲弹打进装甲：碎屑朝外炸成一朵，一圈贴着装甲面甩出去，接着弹孔里还往外喷一阵。大的飞得远、落地还会弹"""
    if comp.FINE[0]: k *= 1.7
    def make():
        r = np.random.RandomState(seed+1); u = np.asarray(nrm, float)*0.9-np.asarray(inc, float)*0.35+np.array([0, 0, 0.18]); n = [int(q*k) for q in (380, 1250, 900, 760)]; V = [cone(r, n[0], u, 0.75, 120, 420, 1.0), cone(r, n[1], u, 0.62, 16, 150, 2.0), cone(r, n[2], nrm, 0.16, 0.1, 0.2, 1.0), cone(r, n[3], u+np.array([0, 0, 0.5]), 0.42, 5, 24, 1.3)]
        ax = np.asarray(nrm, float)/np.linalg.norm(nrm); a = np.cross(ax, [0, 0, 1.0]); a /= np.linalg.norm(a); b = np.cross(ax, a); ph = r.uniform(0, 2*math.pi, n[2]); th = r.normal(1.22, 0.16, n[2]); V[2] = (np.cos(th)[:, None]*ax+(np.sin(th)*np.cos(ph))[:, None]*a+(np.sin(th)*np.sin(ph))[:, None]*b)*(14+120*r.rand(n[2])**2.0)[:, None]
        s = np.concatenate([r.uniform(0.004, 0.007, n[0]), np.clip(r.lognormal(math.log(0.0056), 0.55, n[1]), 0.0025, 0.024), np.clip(r.lognormal(math.log(0.0052), 0.52, n[2]), 0.0025, 0.020), np.clip(r.lognormal(math.log(0.0046), 0.40, n[3]), 0.0025, 0.012)]); L = np.concatenate([r.uniform(0.04, 0.11, n[0]), 0.22+1.15*r.rand(n[1])**1.7, 0.20+0.95*r.rand(n[2])**1.8, r.uniform(0.25, 0.85, n[3])]); b_ = np.concatenate([np.zeros(n[0]), r.exponential(0.012, n[1]), r.exponential(0.010, n[2]), np.minimum(r.exponential(0.30, n[3])+0.03, 1.5)]); w = np.asarray(vel, float); return np.repeat(np.asarray(p, float)[None], sum(n), 0)+r.randn(sum(n), 3)*0.03+w*b_[:, None], np.concatenate(V)+w, s, L, b_, 2.4      # 车还在走：后喷出来的跟着弹孔走
    hot(c, T-t0, ("spall", round(t0, 3), seed), make, inten, wk)
def embers(c, T, t0, p, vel, seed, n=1500, up=(9, 42), dur=4.2, spread=0.55, last=0.0, k=1.0):
    """炸出来的火星子：成千上万往上喷，拖着弧线落一地。last：喷多久"""
    if comp.FINE[0]: n = int(n*2.0)
    def make(): r = np.random.RandomState(seed+5); s = np.clip(r.lognormal(math.log(0.010*k), 0.5, n), 0.005*k, 0.040*k); return np.repeat(np.asarray(p, float)[None], n, 0)+r.randn(n, 3)*0.28, cone(r, n, (0, 0, 1.0), spread, up[0], up[1], 1.5)+np.asarray(vel, float), s, (0.45+2.4*r.rand(n)**1.5)*min(1.0, dur/3.5), r.uniform(0, 1, n)*last if last else r.exponential(0.03, n), dur
    hot(c, T-t0, ("emb", round(t0, 3), seed), make, 0.8)
HATCH = {"99a": ((-0.46, -0.30, 0.93), (0.52, -0.36, 0.92)), "bmp2": ((0.0, -0.1, 0.55),), None: ((-0.46, -0.32, 0.80), (0.46, -0.32, 0.80))}
def hatchfire(c, u, T, t1, t2, k=1.0):
    """弹药没炸、先烧起来：火从舱口往外喷，带着火星"""
    a = T-t1
    if a < 0 or T > t2+0.7: return
    P = u.pose(min(T, u.dead[0]-1e-3) if u.dead and u.dead[1] == "cook" else T)["turret"]; g = float(1-ss(T, t2, t2+0.7))
    for i, q in enumerate(HATCH.get(u.kind, HATCH[None])):
        ai = a-0.07*i; sc = (0.30, 0.24)[i % 2]*k
        if ai < 0: continue
        p = ap(P, q); v = dict(sim("cookoff").at(min(5+ai*24*1.25, 108), soft=0.12)); am = 1.5; d1 = ragged(dict(d=v["d"], h=v["h"]), am, 0.5, u.seed+i*3+1, ai*2.5)["d"]; f1 = ragged(dict(d=v["f"], h=v["h"]), am, 0.5, u.seed+i*3+1, ai*2.5)["d"]; k_ = ss((np.arange(d1.shape[0])+0.5)*v["h"], 1.5, 7.0)[:, None, None].astype(np.float32); d1 = v["d"]*(1-k_)+d1*k_; f1 = v["f"]*(1-k_)+f1*k_; c.vol(dict(v, d=d1*g, f=f1*g, h=v["h"]*sc, lo=np.asarray(v["lo"])*sc), p-np.array([0, 0, 1.5*sc]), R2(1.3*i+u.seed)@np.eye(3), 0.55/sc*0.55, SOOT, fire=3.4/sc*0.55, shadow=0.4, glow=0.6*math.exp(-ai/0.5), colors=FIREBALL)
        if ai < 0.12: glowball(c, p+np.array([0, 0, 0.4]), 0.9, (1, 0.70, 0.36), 20*math.exp(-(ai/0.05)**2))
        c.fl.append((p+np.array([0, 0, 1.0]), 190*g*(0.8+0.35*math.sin(T*37+i*2)*math.sin(T*23)), (1.0, 0.55, 0.22))); embers(c, T, t1+0.07*i, p, (0, 0, 0), u.seed*11+i, 520, (6, 19), 3.0+t2-t1, 0.22, t2-t1, 0.55)
def ring(c, T, t0, p, seed=0, k=1.0):
    """炸的那一下，贴着地面往四周推开一圈尘"""
    t = T-t0
    if not 0 < t < 4.5: return
    r0 = k*(2.4+9.5*(1-math.exp(-t/0.36))); w = k*(0.7+2.0*(1-math.exp(-t/0.9))); hz = k*(0.5+1.9*(1-math.exp(-t/0.8))); h = 0.30*k; E = r0+3.0*w; X = np.arange(-E, E, h, dtype=np.float32); Z = np.arange(0, hz*3.2, h, dtype=np.float32); q = np.hypot(X[None], X[:, None]); from scipy.ndimage import map_coordinates; rs = np.random.RandomState(seed+9).rand(24, 24, 24).astype(np.float32); n = 0
    for f, a in ((0.42/k, 0.55), (1.0/k, 0.30), (2.3/k, 0.15)): zz, yy, xx = np.meshgrid(Z*f+3-t*0.5, X*f+17, X*f+5, indexing="ij"); n = n+a*map_coordinates(rs, [zz % 24, yy % 24, xx % 24], order=1, mode="grid-wrap")
    d = np.exp(-((q[None]-r0*(1+0.35*(n-0.5)))/w)**2)*np.exp(-Z[:, None, None]/hz)*np.clip(n*2.6-0.85, 0, 1.3)*math.exp(-t/1.5)*1.5; c.vol(dict(d=d.astype(np.float32), f=None, m=None, lo=np.array([X[0], X[0], 0.0]), h=h), np.asarray(p, float)+np.array([WN[0], WN[1], 0])*0.35*t, np.eye(3), 0.42/k, LAKEC if land().mask(np.array([p[0]]), np.array([p[1]]))[0][0] < 0.5 else DUSTC, shadow=0.45)
@nb.njit(cache=True, fastmath=True, parallel=True)
def _slide(d, sx, sy, x0, x1, y0, y1):
    nz, ny, nx = d.shape; o = np.zeros((nz, ny+y0+y1, nx+x0+x1), np.float32)
    for k in nb.prange(nz):
        ax = sx[k]+x0; ay = sy[k]+y0; ix = int(np.floor(ax)); iy = int(np.floor(ay)); fx = ax-ix; fy = ay-iy
        for j in range(ny):
            for i in range(nx):
                v = d[k, j, i]
                if v > 1e-5: o[k, j+iy, i+ix] += v*(1-fx)*(1-fy); o[k, j+iy, i+ix+1] += v*fx*(1-fy); o[k, j+iy+1, i+ix] += v*(1-fx)*fy; o[k, j+iy+1, i+ix+1] += v*fx*fy
    return o
def drag(q, u, T, R, w, a):
    """车还在往前滚：已经喷出去的火和烟留在原地，越高的越是早些时候的（不然一团烟焊在车上跟着平移）。w：往上走多快；a：烧了多久"""
    nz = q["d"].shape[0]; h = q["h"]; z = (np.arange(nz)+0.5)*h; zz = np.linspace(0, z[-1], 14); now = u.hull(T)[:3, 3]; e = np.array([u.hull(T-min(v/w, a))[:3, 3]-now for v in zz]); e[:, 2] = 0
    if np.abs(e).max() < 0.8*h: return q
    l = e@np.asarray(R); sx = np.interp(z, zz, l[:, 0])/h; sy = np.interp(z, zz, l[:, 1])/h; x0, y0 = int(max(0, -sx.min()))+2, int(max(0, -sy.min()))+2; x1, y1 = int(max(0, sx.max()))+3, int(max(0, sy.max()))+3; f = lambda v: None if v is None else _slide(v.astype(np.float32), sx, sy, x0, x1, y0, y1); return dict(q, d=f(q["d"]), f=f(q.get("f")), m=None, lo=np.asarray(q["lo"], float)-np.array([x0, y0, 0])*h)

# ================================================================ 烟柱、残骸
def plume(c, u, T, mpx):
    """烧着的车：近看有火有滚烟，上面接着一根一百多米高、被风吹斜的黑烟柱（近处那团在十几米高已经被风带出十四米，上面那根就从那儿接着走，不然天上会多出一截悬空的）"""
    t0 = u.dead[0]; a = T-t0
    if u.dead[1] == "mob" or a < (0.0 if u.dead[1] == "cook" else 0.3): return      # 殉爆的火和炮塔一起起来，不能炮塔先飞了火才到
    M = u.hull(T); p = ap(M, (0, 0, 0)); D = np.linalg.norm(p-c.ro); k = 1.0 if a < 420 else math.exp(-(a-420)/1500); fine = mpx > 3.0
    if u.dead[1] == "cook" and a < 4.55:
        if a < 0.30: glowball(c, ap(M, (0, 0, 2.6)), 2.6, (1, 0.72, 0.38), 34*math.exp(-(a/0.085)**2)); c.fl.append((ap(M, (0, 0, 3.4)), 9000*math.exp(-(a/0.12)**2), (1.0, 0.62, 0.30)))
        q = dict(sim("cookoff").at(a*24, soft=0.12))
        if mpx > 1.2:      # 模拟出来的头一团是个滚圆的球：越往上扯得越碎
            am = 0.75+0.95*float(ss(a, 0.10, 1.1)); g0 = q["d"]; f0 = q["f"]; d1 = ragged(dict(d=g0, h=q["h"]), am, 0.40, u.seed+3, a*0.5)["d"]; f1 = ragged(dict(d=f0, h=q["h"]), am, 0.40, u.seed+3, a*0.5)["d"]; k_ = ss((np.arange(g0.shape[0])+0.5)*q["h"], 1.5, 6.0)[:, None, None].astype(np.float32); q["d"] = g0*(1-k_)+d1*k_; q["f"] = f0*(1-k_)+f1*k_
        q["m"] = None; q = drag(q, u, T, ldir(M[:3, 1]), 12.5, a)
        c.vol(q, p, ldir(M[:3, 1]), 0.55, SOOT, fire=4.6*(1-0.45*sm(a, 2.6, 4.5)), shadow=0.6, glow=1.2*math.exp(-a/0.42), colors=FIREBALL)      # 离开火以后就是黑烟，不能还透着橙
    if u.dead[1] == "cook" and a < 9 and mpx > 2.0:
        p0 = u.hull(t0); g0 = p0[:3, 3]; k_ = 1.0 if mpx > 25 else min(2.6, 25/mpx)**0.5; ring(c, T, t0, np.array([g0[0], g0[1], float(land()(g0[0], g0[1]))]), u.seed); embers(c, T, t0, ap(p0, (0, 0, 2.2)), p0[:3, 1]*u.v(t0), u.seed*17, int(620+1080*float(ss(mpx, 9, 40))), (10, 46), 4.4, 0.60, 0, 1.0+0.25*(k_-1))
        d_ = B.tossdata(u); e_ = a-d_["tl"]      # 炮塔砸在地上
        if e_ > 0:
            v, k2, dr = drift("graze", e_*24*1.15, 110, (1.0, 1.0, 1.0), 2.0)
            if v is not None: c.vol(dict(v, h=v["h"]*0.8, lo=np.asarray(v["lo"])*0.8), d_["at"]+WN*0.6*dr, ldir(np.array([d_["v"][0], d_["v"][1], 0])/max(np.linalg.norm(d_["v"][:2]), 0.1)), 0.55*k2, LAKEC if land().mask(np.array([p[0]]), np.array([p[1]]))[0][0] < 0.5 else DUSTC, shadow=0.5)
            chunks(c, t0+d_["tl"], d_["at"]+np.array([0, 0, 0.1]), 90, 4, 15, 1.6, u.seed+31, col=(0.40, 0.33, 0.25), w=0.05, up=1.0, floor=float(d_["at"][2]))
    if fine:
        q = sim("wreck").at(T*24+u.seed*23, loop=40, soft=0.10); g = sm(a, 0.4, 5.0) if u.dead[1] == "burn" else sm(a, 2.2, 5.5); q = dict(q); nz, ny, nx = q["d"].shape; z = (np.arange(nz)+0.5)*q["h"]; x = q["lo"][0]+(np.arange(nx)+0.5)*q["h"]; y = q["lo"][1]+(np.arange(ny)+0.5)*q["h"]
        rag = (2.0*np.sin(z*0.9+T*1.3+u.seed)+1.4*np.sin(z*2.3-T*2.1+2.0*u.seed))[:, None]; w = ss(a-np.sqrt((np.maximum(x, 0)[None]/6.5)**2+(z[:, None]/6.0)**2), -0.3, 2.2)*(1-ss(x[None]+rag, 10, 25))*(1-ss(z, 15, 27))[:, None]; wy = 1-ss(np.abs(y-0.5*(y[0]+y[-1]))[None]+0.4*rag, 5.2, 8.4)      # 烟头是一路吹过去的；顺风那头和两边毛着边淡掉（不然碰到模拟盒子的边，天上切出一道直边）
        q["d"] = (q["d"]*w[:, None, :]*wy[:, :, None]).astype(np.float32); q["m"] = None if a < 12 else q.get("m"); q = drag(q, u, T, WR, 6.0, a) if a < 14 else q; c.vol(q, p, WR, 0.95*g*k, BLACK, fire=5.5*g*(k if k > 0.4 else 0), shadow=0.55, glow=0.17*g, colors=FIREBALL)
    q = sim("column").at(T*12+u.seed*41, loop=50, soft=0.08, pl=1 if mpx/c.half > 0.75 else 2 if mpx/c.half > 0.30 else 4); d = q["d"]; nz, ny, nx = d.shape; z = (np.arange(nz)+0.5)*q["h"]; x = q["lo"][0]+(np.arange(nx)+0.5)*q["h"]; age = np.sqrt((np.maximum(x, 0)[None]/3.2)**2+(z[:, None]/6.8)**2); w = ss(a-age, 0.0, 6.0)
    if fine: w = w*ss(z, 9, 22)[:, None]
    y = q["lo"][1]+(np.arange(ny)+0.5)*q["h"]; sd = u.seed*1.9; xm, zm, ym = x[-1], z[-1], 0.5*(y[0]+y[-1]); hw = 0.5*(y[-1]-y[0])      # 顺风那头、两边、顶上都是毛着边稀下去的：碰到模拟盒子的边会在天上切出一道直边
    rx = 0.11*np.sin(z*0.052+T*0.05+sd)+0.07*np.sin(z*0.113-T*0.07+2*sd); rz = 0.08*np.sin(x*0.061-T*0.05+sd)+0.05*np.sin(x*0.13+T*0.06+2*sd); w = w*(1-ss(x[None]/xm+rx[:, None], 0.22, 0.90))**1.5*(1-ss(z[:, None]/zm+rz[None], 0.52, 0.92)); wy = 1-ss(np.abs(y-ym)[None]/hw+0.6*rx[:, None], 0.55, 0.94)
    if a > 420: w = w*(0.45+0.55*k)
    r_ = np.random.RandomState(u.seed*13+5).rand(4); big = {"bmp2": 0.72, "brdm2": 0.6, "pantsir": 1.15}.get(getattr(u, "kind", ""), 1.0); s = big*(0.72+0.55*r_[0])*(1.0+0.45*ss(a, 25, 160))
    if w.max() > 0.02: c.vol(dict(q, d=(d*w[:, None, :]*wy[:, :, None]).astype(np.float32), lo=q["lo"]*(1.0 if fine else s), h=q["h"]*(1.0 if fine else s)), p+np.array([0, 0, -1.0])+(WR@np.array([14.0, 2.5, 0.0]) if fine else 0), R2((0.06 if fine else 0.30)*(r_[1]-0.5))@WR@np.diag([1.0, 1.0 if r_[2] > 0.5 else -1.0, 1.0]), (1.0 if fine else 1/s)*(0.72+0.5*r_[3])*(0.55 if fine else 1.1)*min(1.0, k*1.2), (0.038, 0.035, 0.033), shadow=0.55, step=1.0)

# ================================================================ 开炮、弹着
def drift(name, fr, n, k, hold, soft=0.12):
    """播完最后一帧以后慢慢散：返回 (模拟, 帧, 浓度系数, 被风带走多久)"""
    if fr < n-1: return sim(name, *k).at(max(fr, 0), soft=soft), 1.0, 0.0
    e = (fr-(n-1))/24.0; return (sim(name, *k).at(n-1, soft=soft), math.exp(-e/hold), e) if e < hold*3.2 else (None, 0, 0)
def shotfx(c, e, T, mpx):
    """坦克炮口：火球、烟、打起来的沙；曳光一直飞到弹着点"""
    dt = T-e["T"]; u = UN[e["who"]]; m, g = e["muz"], e["dir"]
    if dt < -0.6/FPS: return
    own = c.S_.sight and c.S_.sight["uid"] == e["who"]       # 自己开的炮：镜子里先一片亮，烟半秒就被风带走
    if own and dt < 3:
        d0 = max(dt, 0); c.veil = (0.97*math.exp(-(d0/0.36)**1.5)+0.13*math.exp(-d0/0.9), 26.0*math.exp(-(d0/0.055)**2), d0)
    D = np.linalg.norm(m-c.ro); R = ldir(g); d_ = max(dt, 0.004)
    if d_ < 14 and not own:
        if d_ < 0.06: v, k, dr = sim("muzzle_slow", 1.0, 1.0, 1.0).at(min(d_*1500, 89)), 1.0, 0.0
        else: v, k, dr = drift("muzzle", (d_-0.06)*24, 84, (1.0, 1.0, 1.0), 3.0)
        if v is not None and d_ > 0.6 and not os.environ.get("OLDMZ"):      # 散开以后会把模拟盒子填满，远看就是个方块：外形慢慢换成椭球，边飘边胀
            nz, ny, nx = v["d"].shape; ax = lambda n: ((np.arange(n)+0.5)/n*2-1).astype(np.float32); X, Y = ax(nx)[None, None], ax(ny)[None, :, None]; zz = ((np.arange(nz)+0.5)/nz).astype(np.float32)[:, None, None]; g_ = float(ss(d_, 0.6, 2.4)); sd = u.seed*1.7+e["T"]
            n_ = np.sin(5.3*X+sd+2.2*zz)+np.sin(6.1*Y+sd*1.7-3.1*zz)+np.sin(9.0*zz+sd*2.3+3.7*X)+0.6*np.sin(12.7*X-7.9*Y+sd); w = ss(np.sqrt(X*X*0.9+Y*Y*0.9+zz*zz)+0.11*n_, 1.08, 0.58)
            if mpx < 6: w = w*(1-0.7*(1-ss(zz, 0.0, 0.16)))
            q_ = 1.0+0.24*dr; lo = np.asarray(v["lo"], float); mid = lo[:2]+np.array([nx, ny])*v["h"]/2; v = dict(v, d=(v["d"]*(1+(w-1)*g_)).astype(np.float32), h=v["h"]*q_, lo=np.array([*(mid+(lo[:2]-mid)*q_), lo[2]*q_])); k = k/q_**1.1*(1.6 if mpx < 6 else 1.0)
        if v is not None: gz = float(land()(m[0]-g[0]*2, m[1]-g[1]*2)); z0 = min(m[2]-gz, 2.6); c.vol(v, m-np.array([0, 0, z0])+WN*0.6*dr, R, 0.78*k, tuple(np.array([0.17, 0.115, 0.08])*(1-ss(d_, 0.05, 0.22))+np.array([0.54, 0.52, 0.49])*ss(d_, 0.05, 0.22)) if D < 600 else (0.54, 0.52, 0.49), DUSTC, fire=(2.5*math.exp(-(d_/0.13)**1.6)*(0.42+0.58*float(ss(d_, 0.0, 0.05))) if D < 600 else 5.0*math.exp(-d_/0.12)), shadow=0.6, glow=(0.35*math.exp(-d_/0.04) if D < 600 else 3.0*math.exp(-d_/0.05)), colors=FIREBALL if D < 600 else GUNFIRE)
    if d_ < 0.13 and not own and D < 600:      # 炮口焰是往前喷的一束，不是一个球：二十来道火舌，中间白、边上橙
        f = math.exp(-(d_/0.028)**2); r = np.random.RandomState(e["n"]*3+1); sx = np.cross(g, [0, 0, 1.0]); sx /= np.linalg.norm(sx); sz = np.cross(sx, g); n = 24; th = r.rand(n)*2*math.pi; ro = np.abs(r.randn(n))*0.30; L_ = (2.2+3.6*r.rand(n))*(1-0.45*np.minimum(ro, 1)); d = g+(sx*np.cos(th)[:, None]+sz*np.sin(th)[:, None])*ro[:, None]
        for j in range(4): x0, x1 = j/4, (j+1)/4; c.lines(m+d*(L_*x0)[:, None], m+d*(L_*x1)[:, None], np.array([[18, 10, 4.2], [14, 5.6, 1.3], [10, 3.3, 0.55], [6, 1.6, 0.18]][j]), 0.16+0.55*math.sin(math.pi*(0.18+0.62*(j+0.5)/4))*(0.6+0.5*r.rand(n)), f*0.085)
        glowball(c, m+g*0.5, 0.20, (1, 0.86, 0.60), 34*f); glowball(c, m+g*2.4, 3.4, (1, 0.55, 0.22), 0.30*math.exp(-(d_/0.05)**2)); c.fl.append((m+g*2.5+np.array([0, 0, 0.5]), 5200*math.exp(-(d_/0.05)**2), (1.0, 0.62, 0.30)))
    elif d_ < 0.13 and not own: glowball(c, m+g*1.6, 1.3, (1, 0.66, 0.34), 26*math.exp(-(d_/0.045)**2)); glowball(c, m+g*0.6, 0.35, (1, 0.85, 0.6), 150*math.exp(-(d_/0.03)**2)); c.fl.append((m+g*2.5+np.array([0, 0, 0.5]), 5200*math.exp(-(d_/0.05)**2), (1.0, 0.62, 0.30)))
    if D < 700 and not own: sparks(c, e["T"], m+g*0.3, 60, 25, 150, 0.20, g, 0.15, e["n"], col=(10, 5.0, 1.8), w=0.010, drag=5.0)
    fly = e["Th"]-e["T"]
    if 0 <= dt < fly+0.03 and not (c.S_.sight and not own and D < 200):
        q = lambda x: m+(e["hit"]-m)*x+np.array([0, 0, 4.9*fly*fly*x*(1-x)]); x1 = min(dt/fly, 1.0); x0 = max(0.0, x1-34.0/e["range"]); a, b = q(x0), q(x1); wpx = max(0.05, np.linalg.norm(b-c.ro)*c.tx*2/c.W*1.5); c.lines([a], [b], (6.0, 3.0, 1.1), wpx*2.0, 0.55, fade=(0.0, 1.0)); c.lines([L3_(a, b, 0.6)], [b], (12, 8.5, 5.0), wpx*0.9, 1.6, fade=(0.1, 1.0))
def L3_(a, b, t): return np.asarray(a)*(1-t)+np.asarray(b)*t
def hitfx(c, e, T, mpx):
    dt = T-e["Th"]; p, g = e["hit"], e["dir"]
    if dt < -0.5/FPS: return
    d = max(dt, 0.0); D = np.linalg.norm(p-c.ro); gh = np.array([g[0], g[1], 0]); gh /= np.linalg.norm(gh)
    if e["res"] == "sand":
        v, k, dr = drift("graze", d*24*1.15, 110, (1.0, 1.0, 1.0), 3.0)
        if v is not None: gz = float(land()(p[0], p[1])); c.vol(v, np.array([p[0], p[1], gz-0.15])-gh*0.8+WN*0.7*dr, ldir(gh), 0.62*k, DUSTC if land().mask(p[:1], p[1:2])[0][0] > 0.5 else LAKEC, shadow=0.6)
        chunks(c, e["Th"], np.array([*p[:2], float(land()(p[0], p[1]))+0.2]), 360, 9, 46, 2.6, e["n"]+3, col=(0.66, 0.50, 0.34), w=0.030, up=1.1, spread=0.75, floor=float(land()(p[0], p[1]))-3)
        if d < 0.08: glowball(c, p, 0.5, (1, 0.8, 0.5), 30*math.exp(-(d/0.03)**2))
        return
    big = e["res"] in ("cook", "burn")
    if d < 0.30: glowball(c, p-g*0.2, 0.75 if big else 1.2, (1, 0.80, 0.52), (150 if big else 240)*math.exp(-(d/0.045)**2)); glowball(c, p-g*0.4, 2.6, (1, 0.62, 0.30), 9*math.exp(-(d/0.07)**2)); c.fl.append((p-g*1.0+np.array([0, 0, 0.6]), 4200*math.exp(-(d/0.06)**2), (1.0, 0.70, 0.42)))
    if isinstance(e["at"], str) and mpx > 6:
        nr = -g*0.55+np.array([0, 0, 0.20])+(p-UN[e["at"]].hull(e["Th"])[:3, 3])*np.array([1, 1, 0])*0.35; nr /= np.linalg.norm(nr); far = float(ss(mpx, 9, 40)); ub = UN[e["at"]]; spall(c, T, e["Th"], p, nr, g, e["n"], (1.0 if big else 0.8)*(0.34+0.66*far), 1.0, ub.hull(e["Th"])[:3, 1]*ub.v(e["Th"]), 0.55+0.45*far)      # 火花四射
        if D < 220:
            chunks(c, e["Th"], p, 46, 7, 30, 1.9, e["n"]+77, col=(0.055, 0.052, 0.045), w=0.075, up=0.5)      # 打碎的爆反块、裙板、工具箱
            if d < 3.0 and not comp.FINE[0]: c.lines([p-g*0.02+np.array([0, 0, 0.045])], [p-g*0.02-np.array([0, 0, 0.045])], (1.0, 0.50*math.exp(-d/1.1)+0.08, 0.16*math.exp(-d/0.6)), 0.10, 34*math.exp(-d/0.75), bias=0.45)      # 烧红的弹孔
        u_ = UN[e["at"]]
        if big and u_.dead and u_.dead[1] in ("cook", "burn") and mpx > 8: hatchfire(c, u_, T, e["Th"]+(0.10 if u_.dead[1] == "cook" else 0.24), u_.dead[0]-0.02 if u_.dead[1] == "cook" else e["Th"]+2.3)
    s = 5.2 if e["res"] == "era" else 4.2
    if d < 5: c.explosion(1+d*30*1.7, p-g*0.3+np.array([0, 0, -0.5]), s, e["n"], sig=0.85, alb=(0.17, 0.155, 0.14) if e["res"] == "era" else (0.30, 0.265, 0.22), fire=3.2*math.exp(-(d/0.16)**2), shadow=0.5, glow=1.0*math.exp(-d/0.15), cool=float(1-0.9*ss(d, 0.12, 0.6)), colors=FIREBALL, base=0.5)
    if e["res"] == "era": chunks(c, e["Th"], p, 70, 8, 34, 1.6, e["n"], col=(0.07, 0.065, 0.06), w=0.05, up=0.4)
    if isinstance(e["at"], str) and D < 260: shock(c, UN[e["at"]], T, e["Th"], e["n"])
def shock(c, u, T, t0, seed=0):
    """车身猛地一震，落在上面的沙土整层弹起来"""
    d = T-t0
    if d < 0 or d > 3.2: return
    M = u.hull(t0); h = 0.13; hx, hy, hz = u.K["half"]; X = np.arange(-hx-4, hx+4, h); Y = np.arange(-hy-4, hy+5, h); Z = np.arange(-0.2, hz+4.5, h); gx, gy, gz = X[None, None], Y[None, :, None], Z[:, None, None]; r = 0.25+3.0*(1-math.exp(-d/0.45)); q = np.sqrt(np.maximum(np.abs(gx)-hx*0.92, 0)**2+np.maximum(np.abs(gy)-hy*0.95, 0)**2+np.maximum(gz-hz*0.72, 0)**2); rs = np.random.RandomState(seed).rand(24, 24, 24).astype(np.float32); from scipy.ndimage import map_coordinates
    n = 0
    for f, a in ((0.75, 0.6), (1.7, 0.4)): zz, yy, xx = np.meshgrid(Z*f+7-d*0.9, Y*f+31, X*f+11, indexing="ij"); n = n+a*map_coordinates(rs, [zz % 24, yy % 24, xx % 24], order=1, mode="grid-wrap")
    w = 0.30+0.55*r; dd = np.exp(-((q-r*0.72)/w)**2)*np.clip(n*2.3-0.72, 0, 1.4)*(0.55+0.9*math.exp(-d/0.7))*math.exp(-d/1.15)*ss(gz+0.2, 0, 0.4)*ss(hz+4.4-gz, 0, 1.5); c.vol(dict(d=dd.astype(np.float32), f=None, m=None, lo=np.array([X[0], Y[0], Z[0]]), h=h), M[:3, 3]+np.array([WN[0], WN[1], 0])*0.25*d, M[:3, :3], 0.30, LAKEC, shadow=0.2)

@nb.njit(cache=True, fastmath=True, inline="always")
def _oct(rs, x, y, z): return 0.52*_n3(rs, x, y, z)+0.27*_n3(rs, x*2.17+9, y*2.17+3, z*2.17+5)+0.14*_n3(rs, x*4.6+1, y*4.6+7, z*4.6)+0.07*_n3(rs, x*9.4, y*9.4+2, z*9.4+8)-0.5
@nb.njit(cache=True, fastmath=True, parallel=True)
def _rag(d, rs, h, f, amp, ox, oy, oz):
    nz, ny, nx = d.shape; o = np.zeros_like(d); A = amp/h
    for k in nb.prange(1, nz-1):
        for j in range(1, ny-1):
            for i in range(1, nx-1):
                x = i*h*f+ox; y = j*h*f+oy; z = k*h*f+oz; a = i+A*_oct(rs, x, y, z)*2; b = j+A*_oct(rs, x+13.3, y+4.1, z+7.7)*2; c = k+A*_oct(rs, x+3.9, y+21.7, z+15.1)*2; a = min(max(a, 0.0), nx-1.001); b = min(max(b, 0.0), ny-1.001); c = min(max(c, 0.0), nz-1.001); i0 = int(a); j0 = int(b); k0 = int(c); fa = a-i0; fb = b-j0; fc = c-k0
                v = ((d[k0, j0, i0]*(1-fa)+d[k0, j0, i0+1]*fa)*(1-fb)+(d[k0, j0+1, i0]*(1-fa)+d[k0, j0+1, i0+1]*fa)*fb)*(1-fc)+((d[k0+1, j0, i0]*(1-fa)+d[k0+1, j0, i0+1]*fa)*(1-fb)+(d[k0+1, j0+1, i0]*(1-fa)+d[k0+1, j0+1, i0+1]*fa)*fb)*fc
                if v > 1e-4: q = 0.9+2.2*(_n3(rs, x*3.1+5, y*3.1+1, z*3.1+9)-0.5); o[k, j, i] = v*max(q, 0.05)
    return o
_rs32 = np.random.RandomState(77).rand(32, 32, 32).astype(np.float32)
def ragged(q, amp, f=0.45, seed=0, drift=0.0):
    """模拟里刚炸开时圆滚滚的：用噪声把形状扯碎（amp：边界最多挪几米）"""
    return q if amp < 0.05 else dict(q, d=_rag(q["d"].astype(np.float32), _rs32, float(q["h"]), f, amp, seed*3.7, seed*1.9+drift, seed*5.3-drift*1.5))
def streamers(c, p0, t, seed, n=15, life=1.5):
    """空爆甩出来的碎片，每一粒拖一条细白烟，划着弧线落下来"""
    if not 0 <= t < life+1.0: return
    r = np.random.RandomState(seed); v = r.randn(n, 3); v /= np.linalg.norm(v, axis=1, keepdims=True); v[:, 2] = np.abs(v[:, 2])*0.75+0.05; v *= r.uniform(6, 17, n)[:, None]; k = r.uniform(1.0, 1.8, n); L = life*r.uniform(0.6, 1.1, n); rgb = tuple(np.array(WHITE)*(c.sun_rgb*0.50+c.sky_rgb*0.72))
    P = lambda x: p0+v*((1-np.exp(-k*x))/k)[:, None]+np.stack([WN[0]*x*0.25, WN[1]*x*0.25, -4.9*x*x*0.62], 1); m = 12
    for i in range(m):
        a = np.minimum(t, L)*(i/m); b = np.minimum(t, L)*((i+1)/m); ag = t-b; al = 0.62*np.exp(-ag/0.40)*np.clip((L+0.9-t)/0.5, 0, 1)*float(ss(t, 0.04, 0.30))*(0.15+0.85*min(1.0, i/5.0)); A_, B_ = P(a), P(b); ok = al > 0.03; c.lines(A_[ok], B_[ok], rgb, (0.03+0.16*np.sqrt(np.maximum(ag, 0)))[ok], al[ok], mode=1)
def grenades(c, u, T, ts, mpx, wall_only=False):
    """烟幕弹：炮塔两侧喷火、十几颗飞出去、空爆连成墙"""
    a = T-ts
    if a < 0: return
    y = u.aim(ts)[0]; M = u.hull(ts); f = M[:3, :3]@np.array([-math.sin(y), math.cos(y), 0]); f[2] = 0; f /= np.linalg.norm(f); fl = 0.72
    if a < fl+0.1:
        S = np.linspace(-46, 46, 12); lz = float(land()(*M[:2, 3]))
        for i, g in enumerate(S):
            t = a-0.035*(i % 6)
            if not 0 <= t < fl: continue
            d = R2(rad(-g))@f; p0 = ap(M, (0, 0.6, 2.0))+d*1.5; p1 = np.array([M[0, 3], M[1, 3], lz+5.0])+d*27; q = lambda x: L3_(p0, p1, x)+np.array([0, 0, 3.5*4*x*(1-x)]); b, a_ = q(t/fl), q(max(0, t/fl-0.029))
            if np.linalg.norm(M[:3, 3]-c.ro) < 110:      # 弹体二十厘米长，快门这点时间里飞出去八十厘米，抹得很淡；后面跟着一小截烟
                tl = [max(0, t/fl-0.029-0.035*j) for j in range(8)]; c.lines([q(v_) for v_ in tl[1:]], [q(v_) for v_ in tl[:-1]], tuple(np.array(WHITE)*(c.sun_rgb*0.45+c.sky_rgb*0.7)), np.array([0.05+0.012*j for j in range(7)]), np.array([0.13*(1-j/7) for j in range(7)]), mode=1); c.lines([a_], [b], (0.10, 0.09, 0.08), 0.055, 0.42, mode=1)
            if t < 0.09: glowball(c, p0, 0.35, (1, 0.7, 0.4), 20*math.exp(-(t/0.04)**2)); puffs(c, [p0+d*0.6], np.array([t+0.02]), 0.25, 1.1, WHITE, 0.35, 0.5, seed=i)
        return
    t = a-fl; z0 = float(land()(*M[:2, 3]))
    if t < 9 and np.linalg.norm(M[:3, 3]-c.ro) < 110:      # 离镜头近：每三颗一团，炸开的碎片拖着烟洒下来（细模拟）
        for i, g in enumerate((-42, -21, 0, 21, 42)):
            d = R2(rad(-g))@f; tt = t-0.05*(i*2 % 5); q = np.array([M[0, 3], M[1, 3], 0])+d*(26.5+1.2*math.sin(i*2.1)); q[2] = float(land()(q[0], q[1]))-0.15
            if tt > 0:
                for j, (bx, by, bz) in enumerate(((0.3, 0.2, 3.9), (3.6, 1.9, 3.1), (-3.4, -1.6, 3.3))): e = R2(i*1.9)@np.array([bx, by*(1.0 if i % 2 else -1.0), bz]); streamers(c, q+e, tt-0.05*j, 900+i*10+j)
                c.vol(ragged(sim("smoke1").at(min(tt*24, 226), soft=0.10), 1.9*math.exp(-tt/3.0)*min(1.0, tt/0.10+0.3)+0.25, seed=i+1, drift=tt*0.25), q+WN*0.35*max(0, tt-1.0)*np.array([1, 1, 0]), R2(i*1.9)@np.diag([1.0, 1.0 if i % 2 else -1.0, 1.0]), 0.60, (0.66, 0.655, 0.645), shadow=0.55, g=0.5)
    elif t < 5.4: c.vol(sim("screen").at(t*24, soft=0.10), np.array([M[0, 3], M[1, 3], float(land()(*M[:2, 3]))-0.2]), ldir(f), 0.62, WHITE, shadow=0.55, g=0.5)
def smokewall(c, T):
    """烟墙：第一批各车自己放的，三段高低不齐，半分钟后开始散；第二批炮兵打的，挡着河谷"""
    for T0, x, y, s, o, w in B.WALLS:
        t = T-T0; hold, fade = (27, 13) if w == 1 else (70, 25)
        if t < 0.3 or t > hold+fade*3.2: continue
        x1 = x-2.2*min(t, 70)
        if not inview(c, (x1, y, 10), 130): continue
        q = sim("wall").at(min(t*4.8+(o*0.25 if t > 20 else 0), 479), soft=0.07, pl=(lambda m: 1 if m > 0.70 else 2 if m > 0.30 else 4)(ppm(c, (x1, y, 8))/c.half)); k = 1.0 if t < hold else math.exp(-(t-hold)/fade); sz = np.array([s*(1.0+0.12*math.sin(o)), s, s*(0.80+0.35*((o*7) % 10)/10)]); a = 0.09*math.sin(o*1.7+T0); c.vol(ragged(dict(q, lo=q["lo"]*s, h=q["h"]*s), 5.0*math.exp(-t/14)+1.2, 0.15, 1+o % 7, t*0.10), (x1, y, float(land()(x1, y))-0.4), R2(a)@np.diag([-1.0 if o in (90, 330) else 1.0, 1.0, 1.0]), 0.26*k*min(1, t/1.6)*(0.8+0.4*((o*3) % 7)/7), (0.68, 0.675, 0.665), shadow=0.6, g=0.5)

def tube(c, P, r, dens, alb, sig=0.5, seed=0, h=None, shadow=0.25, fire=0.0):
    """一条立体的烟：沿 P（一串点）把一团团烟撒进格子，边上被噪声啃碎。r 半径、dens 浓度都是逐点的"""
    P = np.asarray(P, float); n = len(P); ax = P[-1]-P[0]; L = np.linalg.norm(ax)
    if L < 0.5: return
    X = ax/L; Y = np.cross([0, 0, 1.0], X); Y = Y/np.linalg.norm(Y) if np.linalg.norm(Y) > 1e-3 else np.array([1.0, 0, 0]); Z = np.cross(X, Y); R = np.stack([X, Y, Z], 1); q = (P-P[0])@R; r = np.broadcast_to(np.asarray(r, float), (n,)); m = r.max()*1.9+0.5; lo = q.min(0)-m; hi = q.max(0)+m; D = max(3.0, float(np.linalg.norm(P-c.ro, axis=1).min())); h = h or max(0.10, float(np.percentile(r, 20))*0.16, D*0.0022, ((hi-lo).prod()/3.2e6)**(1/3)); d = np.zeros([int(math.ceil(a/h))+1 for a in (hi-lo)[::-1]], np.float32); rs = np.random.RandomState(seed).rand(32, 32, 32).astype(np.float32); s_ = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]; _tube(d, (q-lo)/h, (r/h).astype(np.float64), np.broadcast_to(np.asarray(dens, float), (n,)).astype(np.float64), s_, rs, h, float(seed)); c.vol(dict(d=d, f=None, m=None, lo=lo-h/2, h=h), P[0], R, sig, alb, shadow=shadow, step=0.9)
@nb.njit(cache=True, fastmath=True)
def _n3(rs, x, y, z):
    x = x % 32; y = y % 32; z = z % 32; i = int(x); j = int(y); k = int(z); fx = x-i; fy = y-j; fz = z-k; fx = fx*fx*(3-2*fx); fy = fy*fy*(3-2*fy); fz = fz*fz*(3-2*fz); i = i % 32; j = j % 32; k = k % 32; i1 = (i+1) % 32; j1 = (j+1) % 32; k1 = (k+1) % 32
    return ((rs[k,j,i]*(1-fx)+rs[k,j,i1]*fx)*(1-fy)+(rs[k,j1,i]*(1-fx)+rs[k,j1,i1]*fx)*fy)*(1-fz)+((rs[k1,j,i]*(1-fx)+rs[k1,j,i1]*fx)*(1-fy)+(rs[k1,j1,i]*(1-fx)+rs[k1,j1,i1]*fx)*fy)*fz
@nb.njit(cache=True, fastmath=True, parallel=True)
def _tube(d, q, r, w, s, rs, h, seed):
    nz, ny, nx = d.shape; n = q.shape[0]
    for k in nb.prange(nz):
        for a in range(n-1):
            x0, y0, z0 = q[a]; x1, y1, z1 = q[a+1]; R = max(r[a], r[a+1])*1.7+1
            if k < min(z0, z1)-R or k > max(z0, z1)+R: continue
            dx = x1-x0; dy = y1-y0; dz = z1-z0; L2 = dx*dx+dy*dy+dz*dz+1e-9
            for j in range(max(0, int(min(y0, y1)-R)), min(ny, int(max(y0, y1)+R)+2)):
                for i in range(max(0, int(min(x0, x1)-R)), min(nx, int(max(x0, x1)+R)+2)):
                    t = ((i-x0)*dx+(j-y0)*dy+(k-z0)*dz)/L2; t = 0.0 if t < 0 else 1.0 if t > 1 else t; rr = r[a]*(1-t)+r[a+1]*t; e = np.sqrt((i-x0-dx*t)**2+(j-y0-dy*t)**2+(k-z0-dz*t)**2)/rr
                    if e > 1.65: continue
                    u = 1.5/rr; b = s[a]/h*u*0.35; m = 0.56*_n3(rs, i*u+seed*3.1, j*u+7.0+seed, k*u+b*0.0)+0.29*_n3(rs, i*u*2.3+11, j*u*2.3, k*u*2.3+5)+0.15*_n3(rs, i*u*5.1+3, j*u*5.1+9, k*u*5.1); v = (1.12-e+(m-0.5)*1.9)/0.55; v = 0.0 if v < 0 else 1.0 if v > 1 else v; v = v*v*(3-2*v)*(w[a]*(1-t)+w[a+1]*t)
                    if v > d[k, j, i]: d[k, j, i] = v
# ================================================================ 天上的
def mis_path(T0, i=0):
    """防空弹：离筒 → 一路拐向侦察机。第二枚从另一侧的筒出去，到的时候目标已经碎了，从旁边穿过去"""
    u = UN["P1"]; P = u.pose(T0); p0 = ap(P["gun"], ((0.9, -0.9)[i], 3.0, 0.2)); d0 = P["gun"][:3, 1]; tgt = UN["DRONE"].p(B.DRHIT-1e-3)+np.array([13.0, -6.0, 9.0])*i; L = np.linalg.norm(tgt-p0); dur = 3.15; v0 = d0*L*0.85; v1 = (tgt-p0)*1.15; return lambda x: (lambda s: (2*s**3-3*s*s+1)*p0+(s**3-2*s*s+s)*v0+(-2*s**3+3*s*s)*tgt+(s**3-s*s)*v1)(np.clip((x**1.55), 0, 1)), dur
def missiles(c, T, mpx):
    """铠甲的弹：助推烧两秒多，这一段拖着浓烟；助推掉了以后只剩一根细弹、一点尾光，烟很淡"""
    for i, T0 in enumerate(B.SAM):
        t = T-T0
        if t < 0 or t > 60: continue
        q0, dur = mis_path(T0, i); e0 = q0(1.0); ve = (e0-q0(0.99))/0.01; q = lambda x: q0(x) if x <= 1 else e0+ve*(x-1); xm = 1.0 if i == 0 else 1.8; x1 = min(t/dur, xm); n = 240; xs = np.linspace(0, x1, n); bo = ss(xs*dur, 2.05, 2.4); P = np.array([q(x) for x in xs]); age = t-xs*dur; sq = np.sqrt(np.maximum(age, 0)); r = (0.34+0.95*sq)*(1-0.58*bo); w = np.minimum(age, 60)[:, None]; w = w*w/(w+0.4); P = P+WN[None]*w*0.8+(np.stack([1.6*np.sin(xs*61+i), 1.3*np.sin(xs*47+2+i), 1.1*np.sin(xs*83+1)], 1)+0.8*np.stack([np.sin(xs*23+4*i), np.cos(xs*31+i), np.sin(xs*17+2)], 1))*sq[:, None]*0.35; al = 0.95*np.exp(-age/(14-9*bo))*np.clip(age*30, 0, 1)*(1-np.minimum(age*0.4, 0.5)*(0.5+0.32*np.sin(xs*41+i)+0.18*np.sin(xs*93+2*i)))*(1-0.93*bo); bl_ = 1-(1-ss(np.linalg.norm(P-e0, axis=1), 3.0, 20.0))*float(ss(T-B.DRHIT, 0.0, 0.2)); al = al*bl_; af = 1-np.exp(-1.5*al*1.6*r); D = np.linalg.norm(P-c.ro, axis=1)
        rgb = (np.array(WHITE)*(c.sun_rgb*0.62+c.sky_rgb*0.8)); far = D > 260
        if far.any(): idx = np.flatnonzero(far); Tm, I = c.haze_at(float(np.median(D[idx])), c.W/2, c.H*0.4); c.after.append(lambda P=P[idx], r=r[idx], al=af[idx], I=I, Tm=Tm: ribbon(c, P, r, al, (rgb*Tm+I).ravel(), 0.6))
        nr = np.flatnonzero(~far)
        for g_ in np.split(nr, np.flatnonzero(np.diff(nr) > 1)+1):      # 近处的烟是立体的：离发射车近的一段、离镜头近的一段分开算
            if len(g_) < 2: continue
            xs2 = np.linspace(xs[g_[0]], xs[g_[-1]], 70); ag = np.interp(xs2, xs, age); b2 = np.interp(xs2, xs, bo); s2 = np.linalg.norm(np.array([q(x) for x in xs2])-q(0), axis=1); tube(c, np.stack([np.interp(xs2, xs, P[:, k]) for k in range(3)], 1), (0.34+0.95*np.sqrt(np.maximum(ag, 0)))*(1-0.55*b2)*(0.30+0.70*ss(s2, 0, 9.0)), ss(s2, -1.5, 3.5)*np.interp(xs2, xs, al), WHITE, sig=1.5, seed=3+i)
        if x1 < xm:
            p = q(x1); a = q(max(0, x1-0.004)); g = (p-a)/max(np.linalg.norm(p-a), 1e-6); on = t < 2.3; m = Msl(T0, dur*xm, lambda s: q(max(s, 0)/dur), 0.0, ln=3.16 if on else 2.0, w=0.17 if on else 0.095); D_ = np.linalg.norm(p-c.ro); body(c, m, t, True) if D_ < 400 else c.lines([p-g*m.ln], [p], (0.35, 0.34, 0.33), m.w, 1.0, mode=1)
            if on: jet(c, p-g*m.ln*0.98, g, 0.22, 4.4, 1.3 if D_ < 400 else 2.0, T, 3+i); c.fl.append((p-g*3.5, 900, (1, 0.7, 0.4)))
            else: c.lines([p-g*(m.ln+1.3)], [p-g*m.ln], (12, 7, 3.4), 0.10, 1.4, fade=(0.0, 1.0)); glowball(c, p-g*(m.ln+0.2), 0.16, (1, 0.8, 0.55), 12)
    t = T-B.SAM[0] if B.SAM else -1
    if 0 <= t < 14:
        u = UN["P1"]; P = u.pose(B.SAM[0]); g = P["gun"][:3, 1]; h = np.array([g[0], g[1], 0]); h /= np.linalg.norm(h); v, k, dr = drift("launch", t*24, 150, (1.0, 1.0, 1.0), 3.0)
        if v is not None: p = ap(P["gun"], (0, 0, 0)); zz = (np.arange(v["d"].shape[0])+0.5)*v["h"]+np.asarray(v["lo"])[2]; ct = (1-ss(zz, 1.7, 3.3))[:, None, None].astype(np.float32); v = dict(v, d=v["d"]*ct, f=None if v.get("f") is None else v["f"]*ct); c.vol(v, np.array([p[0], p[1], float(land()(p[0], p[1]))])-h*0.4+WN*0.6*dr, ldir(h), 0.60*k, (0.70, 0.69, 0.67), LAKEC, fire=3.0*math.exp(-(t % 1.1)/0.10) if t < 1.6 else 0.0, shadow=0.55, colors=GUNFIRE)
        for i, T0 in enumerate(B.SAM):
            q = T-T0
            sd = (0.9, -0.9)[i]
            if 0 <= q < 0.2: glowball(c, ap(P["gun"], (sd, -1.0, 0.2)), 0.45, (1, 0.78, 0.48), 18*math.exp(-(q/0.07)**2)); glowball(c, ap(P["gun"], (sd, -1.6, 0.2)), 2.4, (1, 0.70, 0.40), 0.7*math.exp(-(q/0.09)**2)); c.fl.append((ap(P["gun"], (sd, -3.0, 0.2)), 5200*math.exp(-(q/0.08)**2), (1, 0.72, 0.42)))
def basis(ax, k=0.0):
    ax = np.asarray(ax, float)/np.linalg.norm(ax); u = np.array([1.0, 0, 0]) if abs(ax[0]) < 0.8 else np.array([0, 1.0, 0]); x = np.cross(u, ax); x /= np.linalg.norm(x); y = np.cross(ax, x); a, b = math.cos(k), math.sin(k); return np.stack([x*a+y*b, y*a-x*b, ax], 1)
def airburst(c, T, T0, p, v, size, seed, ax):
    """空中炸开：一闪，两个半球对起来的火球裹住机体（带着目标的速度，很快被空气拖住），火里翻出黑烟；弹片、火星四散，着火的碎块各拖一条烟"""
    t = T-T0
    if t < 0 or t > 6.2: return
    q = p+v*0.32*(1-math.exp(-t/0.32))+WN*0.8*t+np.array([0, 0, 0.7*t]); z = max(float((q-c.ro)@c.fwd)-size, 4.0); k_ = size/170.0/z/c.tx*0.5*c.W/c.half; pl = 4 if k_ < 0.34 else 2 if k_ < 0.70 else 1; fr = 2+t*30*1.12
    if fr < 187:
        vox = V._expl(ge().at(fr, pl), size, cool=float(1-0.92*ss(t, 0.30, 1.25)), base=1.0, pl=pl)
        ux = np.asarray(ax, float)/np.linalg.norm(ax)
        if comp.FINE[0]:      # 单张大图：模拟盒子的两侧太平，火球像个方块；用大块的噪声把整团扯歪、边缘扯碎（烟和火用同一套位移）
            big = lambda g, o: None if g is None else _rag(_rag(g.astype(np.float32), _rs32, float(vox["h"]), 0.085, size*0.20, 3.1+seed, 7.7, 1.3+o), _rs32, float(vox["h"]), 0.30, size*0.050, 11.0, 2.9+seed, 5.1+o)
        for j, s_ in enumerate((1, -1)): c.vol(vox if not comp.FINE[0] else dict(vox, d=big(vox["d"], j*9.0), f=big(vox["f"], j*9.0)), q-ux*s_*size*0.13, basis(ux*s_, seed+j*2.1), 1.15*14.0/size, (0.085, 0.078, 0.072), fire=4.6*math.exp(-(t/0.50)**2), shadow=0.35, glow=1.5*math.exp(-t/0.16), colors=FIREBALL)
    if t < 0.3: glowball(c, p, 0.8, (1, 0.92, 0.78), 90*math.exp(-(t/0.035)**2)); glowball(c, p, size*0.55, (1, 0.72, 0.42), 1.5*math.exp(-(t/0.06)**2))
    c.fl.append((q, 15000*math.exp(-(t/0.08)**2)+3800*math.exp(-(t/0.45)**2), (1, 0.66, 0.36)))
    sparks(c, T0, p, 420, 24, 125, 0.75, None, 1.0, seed, w=0.018, drag=1.9, inten=0.8); sparks(c, T0+0.03, p, 160, 6, 40, 1.5, np.array([0, 0, 0.6]), 1.0, seed+1, w=0.022, drag=0.9, inten=0.6); chunks(c, T0, p, 150, 9, 62, 3.4, seed+2, col=(0.07, 0.068, 0.065), w=0.13, up=0.12, floor=-1e3)
    r = np.random.RandomState(seed*7+1)
    for i in range(7):      # 着火的碎块
        d = r.randn(3); d[2] = abs(d[2])*0.7+0.1; d /= np.linalg.norm(d); w = d*r.uniform(12, 34)+v*0.7; kd = r.uniform(0.35, 0.8); L = r.uniform(1.3, 3.4); wd = r.uniform(0.10, 0.22)
        def P(x): x = np.asarray(x, float)[..., None]; e = (1-np.exp(-kd*x))/kd; return p+w*e-np.array([0, 0, 9.8])*(x-e)/kd
        n = 46; tt = np.linspace(max(0.0, t-2.6), t, n); Q = P(tt); age = t-tt; Q = Q+WN*0.8*age[:, None]; al = 0.62*np.exp(-age/0.9)*np.clip(age*16, 0, 1)*np.clip(tt*9, 0, 1)*np.clip((L+1.2-tt)/1.2, 0, 1); Tm, I = c.haze_at(float(np.linalg.norm(Q[-1]-c.ro)), c.W/2, c.H*0.4); rgb = np.array((0.075, 0.070, 0.066))*(c.sun_rgb*0.6+c.sky_rgb*0.8); c.after.append(lambda Q=Q, age=age, al=al, wd=wd, col=(rgb*Tm+I).ravel(): ribbon(c, Q, wd+0.55*np.sqrt(np.maximum(age, 0)), al, col, 0.5))
        if t < L: h = P(t); g = h-P(max(t-0.02, 0)); g /= max(np.linalg.norm(g), 1e-6); f = (1-t/L)**0.5; m = 6; x = np.arange(m)/m; jx = (np.cross(g, c.fwd)[None]*(np.sin(x*9+T*31+i*2)*x)[:, None])*wd*0.9; jx = np.vstack([jx, jx[-1:]]); c.lines(h-g*(wd*6*x)[:, None]+jx[:-1], h-g*(wd*6*(x+1.0/m))[:, None]+jx[1:], np.stack([9-4*x, 3.6-2.4*x, 0.9-0.75*x], 1), wd*(0.62-0.40*x), f*(0.75-0.55*x)*(0.75+0.45*wob(T, 11+i, 12)))
def slip(c, T, p, v, a, sc, seed, k=1.0):
    """烧着往下掉：油火被气流往后拽，火舌顺着来的方向拖"""
    ax = -np.asarray(v, float)*0.9+np.array([0, 0, 7.0]); q = dict(sim("cookoff").at(min(6+a*24*1.2, 108), soft=0.12)); h = (np.arange(q["d"].shape[0])+0.5)*q["h"]; k_ = ss(h, 1.5, 7.0)[:, None, None].astype(np.float32); d1 = ragged(dict(d=q["d"], h=q["h"]), 1.7, 0.5, seed, a*3.0)["d"]; f1 = ragged(dict(d=q["f"], h=q["h"]), 1.7, 0.5, seed, a*3.0)["d"]; d1 = q["d"]*(1-k_)+d1*k_; f1 = q["f"]*(1-k_)+f1*k_; R_ = basis(ax, seed*1.3+a*1.1); g = float(ss(a, 0, 0.18))*k
    c.vol(dict(q, d=d1*g, f=f1*g, h=q["h"]*sc, lo=np.asarray(q["lo"])*sc), np.asarray(p)-R_[:, 2]*2.2*sc, R_, 0.60/sc*0.55, (0.05, 0.046, 0.042), fire=3.6/sc*0.55, shadow=0.3, glow=0.35, colors=FIREBALL); c.fl.append((np.asarray(p)+R_[:, 2]*7*sc, 1500*g*(sc/0.3)**2*(0.8+0.3*wob(T, 4, 11)), (1, 0.6, 0.3)))
def dronefall(c, T):
    t = T-B.DRHIT; D = UN["DRONE"]
    if t < 0: return
    p = D.p(B.DRHIT); M = np.array(D.pose(B.DRHIT-1e-3)); v0 = (D.p(B.DRHIT)-D.p(B.DRHIT-0.1))/0.1; q0 = p+M[:3, 0]*-1.6+M[:3, 2]*1.2; airburst(c, T, B.DRHIT, q0, v0, 12.5, 5, (0.15, -0.55, 0.8)); at = lambda x: ap(np.array(D.pose(B.DRHIT+1e-3+x)), (-1.0, -0.6, 1.6))
    n = 130; tt = np.linspace(0, t, n); P = np.array([at(x) for x in tt]); age = t-tt; P = P+WN[None]*age[:, None]*0.8; Dd = float(np.median(np.linalg.norm(P-c.ro, axis=1)))
    if Dd > 500: Tm, I = c.haze_at(Dd, c.W/2, c.H*0.4); rgb = np.array((0.10, 0.092, 0.085))*(c.sun_rgb*0.9+c.sky_rgb); c.after.append(lambda: ribbon(c, P, 1.6+2.6*np.sqrt(age), 0.85*np.exp(-age/16)*np.clip(age*9, 0, 1), (rgb*Tm+I).ravel(), 0.7)); glowball(c, P[-1], 2.0, (1, 0.55, 0.22), 7*(0.8+0.3*wob(T, 4, 9)))
    else: tube(c, P[::2], 0.65+2.0*np.sqrt(age[::2]), np.exp(-age[::2]/9)*np.clip((age[::2]-0.10)*7, 0, 1), (0.060, 0.055, 0.050), sig=1.25, seed=9); slip(c, T, P[-1], (at(t)-at(max(t-0.05, 0)))/0.05 if t > 0.05 else v0, t, 0.50, 5)
def arty(c, T, mpx):
    for i, (t0, x, y, k) in enumerate(B.ARTY):
        d = T-t0
        if d < -0.5/FPS or d > 22: continue
        z = float(land()(x, y))
        if not inview(c, (x, y, z+10), 45): continue
        p = np.array([x, y, z-0.2]); sd = land().mask(np.array([x]), np.array([y]))[0][0]; v, kk, dr = drift("heburst", d*24*1.05, 130, (1.0, 1.0, 1.0), 4.5)
        if v is not None: s = 1.35*k; c.vol(dict(v, lo=v["lo"]*s, h=v["h"]*s), p+WN*0.8*dr, R2(i*1.3), 0.62*kk/s, (0.36, 0.29, 0.205) if sd > 0.5 else (0.30, 0.255, 0.20), DUSTC if sd > 0.5 else (0.50, 0.41, 0.31), fire=5.5*math.exp(-(d/0.13)**2), shadow=0.6, glow=1.8*math.exp(-d/0.08), colors=FIREBALL)
        if d < 0.2: glowball(c, p+np.array([0, 0, 0.9]), 0.55*k, (1, 0.80, 0.52), 40*math.exp(-(max(d, 0)/0.04)**2)); glowball(c, p+np.array([0, 0, 1.6]), 4.5*k, (1, 0.62, 0.30), 1.0*math.exp(-(max(d, 0)/0.055)**2)); sparks(c, t0, p+np.array([0, 0, 0.4]), 90, 20, 95, 0.35, np.array([0, 0, 1.0]), 1.1, 300+i, w=0.016, drag=3.0, inten=0.7); c.fl.append((p+np.array([0, 0, 2.5]), 9000*math.exp(-(max(d, 0)/0.07)**2), (1, 0.66, 0.36)))
        chunks(c, t0, p+np.array([0, 0, 0.3]), 360, 10, 52, 3.4, 40+i, col=(0.60, 0.45, 0.30) if sd > 0.5 else (0.42, 0.34, 0.25), w=0.062*k, up=1.4, floor=z)
# ================================================================ 导弹
class Msl:
    """一枚导弹：P(t) 位置；ign 发动机点火；r0、rg 尾烟粗细；life 尾烟散掉要多久"""
    def __init__(s, T0, dur, P, ign=0.0, r0=0.2, rg=0.6, life=8.0, alb=None, ln=1.7, w=0.17, dens=0.85, inten=1.0, burn=99.0): s.burn = burn; s.T0 = T0; s.dur = dur; s.P = P; s.ign = ign; s.r0 = r0; s.rg = rg; s.life = life; s.alb = alb or WHITE; s.ln = ln; s.w = w; s.dens = dens; s.inten = inten
def msl_atgm(e):
    """反坦克导弹：离架后先往前窜，再压到瞄准线上"""
    m, q, T0 = e["muz"], e["hit"], e["T"]; g = UN[e["who"]].hull(T0)[:3, 1]; dur = e["Th"]-T0; hg = e["loft"]; L = np.linalg.norm(q-m)
    def P(t): x = min(max(t/dur, 0), 1); u = 0.30*x+0.70*x**1.3; b = m*(1-u)+q*u+np.array([0, 0, hg*math.sin(math.pi*u**0.8)]); k = math.exp(-u*L/60.0); return b*(1-k)+(m+g*u*L+np.array([0, 0, -0.6*min(u*L/12, 1)]))*k
    return Msl(T0, dur, P, 0.0, 0.12, 0.34, 4.0, ln=1.8, w=0.16, dens=0.62, burn=2.5 if e["who"][0] == "Z" else 4.2)
def msl_hq(i):
    """红旗-17：冷弹出十几米，点火，拐弯，直奔目标"""
    T0 = B.HQ[i]; H = UN["H1"].pose(T0)["turret"]; p0 = ap(H, ((-0.55, 0.55)[i], -0.1, 2.4)); ig = 0.72; T1 = B.KADOWN if i == 0 else B.HQ2[0]
    if i == 0: q = UN["KA1"].p(B.KADOWN-1e-3)+np.array([0, 0, -0.8])
    else: x, y = B.HQ2[1]; q = np.array([x, y, float(land()(x, y))+2.0])
    up = np.array([0, 0, 1.0]); h1 = 25.0*ig-4.9*ig*ig; p1 = p0+up*h1; L = np.linalg.norm(q-p1); v0 = up*L*0.16; v1 = (q-p1)*1.12; dur = T1-T0
    def P(t):
        if t < ig: return p0+up*(25.0*t-4.9*t*t)
        x = min((t-ig)/(dur-ig), 1.0); s = 0.045*x+0.955*x**1.75; return (2*s**3-3*s*s+1)*p1+(s**3-2*s*s+s)*v0+(-2*s**3+3*s*s)*q+(s**3-s*s)*v1
    return Msl(T0, dur, P, ig, 0.30, 0.85, 6.5, ln=2.9, w=0.24, dens=0.9, inten=1.5)
_ms = []
def allmsl():
    if not _ms: _ms.extend([msl_atgm(e) for e in B.MSL]+[msl_hq(0), msl_hq(1)])
    return _ms
def paint(c, subs, D):
    """把多边形当实物画进场景（在盖霾、盖烟之前）：4～6 倍超采样抗锯齿，subs 是快门里的几个时刻，平均起来就是拖影"""
    P = np.concatenate([q for z in subs for q, _ in z]); bl = float(c.coc(D))*0.30; m = int(3+3*bl); H, W = c.C.shape[:2]
    if not np.isfinite(P).all(): return
    x0, y0 = np.floor(P.min(0)).astype(int)-m; x1, y1 = np.ceil(P.max(0)).astype(int)+m; x0, y0 = max(x0, 0), max(y0, 0); x1, y1 = min(x1, W), min(y1, H); w, h = x1-x0, y1-y0
    if w < 2 or h < 2: return
    n = 6 if w*h < 60000 else 4 if w*h < 400000 else 2; acc = np.zeros((h*n, w*n, 4), np.float32); o = np.array([x0, y0])
    for z in subs:
        im = np.zeros_like(acc)
        for q, col in z: cv2.fillPoly(im, [np.round((q-o)*n*16).astype(np.int32)], (float(col[0]), float(col[1]), float(col[2]), 1.0), cv2.LINE_8, 4)
        acc += im/len(subs)
    a = cv2.resize(acc, (w, h), interpolation=cv2.INTER_AREA); a = cv2.GaussianBlur(a, (0, 0), bl) if bl > 0.4 else a; a *= (c.distV[y0:y1, x0:x1] > D-0.4)[..., None]; k = a[..., 3:]; z = np.s_[y0:y1, x0:x1]
    c.C[z] = c.C[z]*(1-k)+a[..., :3]; c.S[z] = c.S[z]*(1-k[..., 0]); f = k[..., 0] > 0.35; c.dist[z] = np.where(f, D, c.dist[z]); c.edge[0][z] = np.where(f, 0, c.edge[0][z])
def body(c, m, t, big):
    """导弹弹体：圆柱按朝向逐条算光照，弹头收尖，尾翼、舵面都是真的片；按快门时间拆成几份叠起来，快的自然拖虚"""
    ln, w = m.ln, m.w; P0 = m.P(t); D = float(np.linalg.norm(P0-c.ro)); n = 7 if D < 150 else 4; subs = []; A = (np.array([0.62, 0.62, 0.57]), np.array([0.40, 0.42, 0.33]), np.array([0.10, 0.10, 0.10])) if big else (np.array([0.10, 0.10, 0.10]), np.array([0.20, 0.23, 0.15]), np.array([0.09, 0.09, 0.09])); hv = c.sun-(P0-c.ro)/D; hv /= np.linalg.norm(hv)
    def sh(al, N): return al*(c.sun_rgb*1.05*max(0.0, float(N@c.sun))+c.sky_rgb*(0.62+0.38*N[2])+c.sun_rgb*np.array([1, 0.86, 0.66])*0.10*max(0.0, 0.5-0.5*N[2]))+c.sun_rgb*0.16*max(0.0, float(N@hv))**26
    K = np.array([0, 0.015, 0.04, 0.075, 0.115, 0.16, 0.30, 0.315, 0.62, 0.632, 0.94, 1.0]); R = np.where(K < 0.16, np.clip(1-(np.maximum(0.16-K, 0)/0.16)**1.9, 0, 1)**0.80, 1.0); R[-1] = 0.93; M = [0, 0, 0, 0, 0, 1, 2, 1, 2, 1, 2]; th = np.linspace(-math.pi/2, math.pi/2, 11)
    for j in range(n):
        x = max(0.0, t-j/n*0.5/FPS); p = m.P(x); g = p-m.P(max(0, x-0.012)) if x > 0.012 else m.P(0.012)-m.P(0); g = g/max(np.linalg.norm(g), 1e-6); v = (c.ro-p)/np.linalg.norm(c.ro-p); e1 = np.cross(g, v); q = np.linalg.norm(e1)
        if q < 1e-3: continue
        e1 /= q; e2 = np.cross(e1, g); at = lambda k, r, a: c.px(p-g*(ln*k)+(e1*math.sin(a)+e2*math.cos(a))*(w*0.5*r)); z = []; fins = []
        for i in range(4):      # 尾翼、（大弹）前舵：四片，十字
            a = math.pi/4+i*math.pi/2+0.18; d = e1*math.sin(a)+e2*math.cos(a); N = np.cross(d, g); N = N if N@v > 0 else -N
            for k0, k1, k2, k3, r in ([(1.0, 0.86, 0.90, 0.985, 3.3)]+([(0.285, 0.235, 0.25, 0.28, 2.5)] if big else [])): fins.append((float(d@v), np.array([c.px(p-g*(ln*k)+d*(w*0.5*rr))[0][0] for k, rr in ((k0, 0.9), (k1, 0.9), (k2, r), (k3, r))]), sh(A[1]*0.9, N)))
        z += [(q_, c_) for f, q_, c_ in sorted(fins, key=lambda f: f[0]) if f < 0]
        if g@v < 0: z.append((np.array([at(1.0, 0.93, a)[0][0] for a in np.linspace(0, 2*math.pi, 16)]), np.array([0.015, 0.014, 0.013])*c.sky_rgb))
        for i in range(len(K)-1):
            sl = (R[i+1]-R[i])*w*0.5/max((K[i+1]-K[i])*ln, 1e-6); E0 = [at(K[i], R[i], a)[0][0] for a in th]; E1 = [at(K[i+1], R[i+1], a)[0][0] for a in th]
            for l in range(10): a = 0.5*(th[l]+th[l+1]); N = e1*math.sin(a)+e2*math.cos(a)+g*sl; N /= np.linalg.norm(N); z.append((np.array([E0[l], E0[l+1], E1[l+1], E1[l]]), sh(A[M[i]], N)))
        z += [(q_, c_) for f, q_, c_ in sorted(fins, key=lambda f: f[0]) if f >= 0]; subs.append(z)
    if subs: paint(c, subs, D)
def jet(c, p, g, w, L, k, T, seed):
    """发动机尾焰：里面一道白芯，外面一层橙黄，往后收细，抖着的"""
    v = p-c.ro; e = float(np.linalg.norm(np.cross(g, v/np.linalg.norm(v)))); k = k*(0.16+0.84*min(1.0, e*1.6)); L = L*(0.85+0.25*wob(T, 3+seed, 14)); n = 7; x = np.linspace(0, 1, n+1); A = p-g[None]*(L*x[:-1])[:, None]; E = p-g[None]*(L*x[1:])[:, None]; f = (1-x[:-1])[:, None]; c.lines(A, E, np.array([9.0, 3.4, 0.9])*(0.25+0.75*f)+np.array([0, 3.0, 1.6])*f*f, w*(2.1-1.35*x[:-1]), k*(0.35+0.9*f[:, 0])); m = 4; c.lines(A[:m], E[:m], (30, 25, 17), w*(1.0-0.17*np.arange(m)), k*np.linspace(1.3, 0.35, m)); glowball(c, p-g*L*0.12, w*1.9, (1, 0.82, 0.55), 7*k); glowball(c, p-g*L*0.2, w*11, (1, 0.68, 0.36), 0.22*k)
def fly(c, m, T, seed=0):
    t = T-m.T0
    if t < -0.5/FPS or t > m.dur+m.life*4: return
    te = min(t, m.dur)
    if te > m.ign+1e-3:
        n = 190; tt = np.linspace(m.ign, te, n); P = np.array([m.P(x) for x in tt]); age = t-tt; j = np.sqrt(np.maximum(age, 0))*0.30*m.rg; P = P+WN[None]*np.minimum(age, 60)[:, None]*0.8+np.stack([np.sin(tt*37+seed)*j, np.sin(tt*29+2+seed)*j, np.sin(tt*43+1)*j], 1)+np.stack([np.sin(tt*7.3+seed), np.sin(tt*5.9+2*seed+1), np.sin(tt*8.7+3)], 1)*(0.30*m.rg*np.maximum(age, 0)**0.85)[:, None]; D = np.linalg.norm(P-c.ro, axis=1); al = m.dens*np.exp(-age/m.life)*np.clip(age*28, 0, 1)*(1-np.minimum(age*0.5, 0.55)*(0.5+0.32*np.sin(tt*13.7+seed)+0.18*np.sin(tt*31.0+2*seed)))*(1-0.97*ss(tt, m.burn-0.5, m.burn+0.3)); far = D > 240; bl_ = 1-(1-ss(np.linalg.norm(P-m.P(m.dur), axis=1), *((7.0, 34.0) if m.ln > 2.5 else (3.0, 17.0))))*float(ss(t-m.dur, 0.0, 0.25)); al = al*bl_
        if far.any():
            idx = np.flatnonzero(far); br = np.flatnonzero(np.diff(idx) > 1); 
            for g in np.split(idx, br+1):
                if len(g) < 2: continue
                Tm, I = c.haze_at(float(np.median(D[g])), c.W/2, c.H*0.45); rgb = np.array(m.alb)*(c.sun_rgb*0.58+c.sky_rgb*0.8); c.after.append(lambda P=P[g], r=m.r0+m.rg*np.sqrt(np.maximum(age[g], 0)), a=1-np.exp(-1.4*al[g]/m.dens*1.6*(m.r0+m.rg*np.sqrt(np.maximum(age[g], 0)))), Tm=Tm, I=I, rgb=rgb: ribbon(c, P, r, a, (rgb*Tm+I).ravel(), 0.5))
        nr = np.flatnonzero(~far)
        if len(nr) > 1:
            x2 = np.linspace(tt[nr[0]], tt[nr[-1]], 72); ag = np.interp(x2, tt, age); tube(c, np.stack([np.interp(x2, tt, P[:, k]) for k in range(3)], 1), m.r0*0.9+m.rg*np.sqrt(np.maximum(ag, 0)), np.interp(x2, tt, al/m.dens), m.alb, sig=1.4, seed=3+seed)
    if 0 <= t < m.dur:
        p = m.P(t); g = p-m.P(max(0, t-0.012)) if t > 0.012 else m.P(0.012)-m.P(0); g = g/max(np.linalg.norm(g), 1e-6); D_ = np.linalg.norm(p-c.ro); body(c, m, t, m.ln > 2.5) if D_ < 400 else c.lines([p-g*m.ln], [p], (0.33, 0.33, 0.32), m.w, 1.0, mode=1)
        if t >= m.burn: glowball(c, p-g*m.ln, 0.10, (1, 0.75, 0.5), 5)
        elif t >= m.ign: f = min(1.0, (t-m.ign)/0.05)*float(1-ss(t, m.burn-0.25, m.burn)); st = 1+1.6*math.exp(-(t-m.ign)/0.10); jet(c, p-g*m.ln*0.98, g, m.w*(1.0 if m.ln > 2.5 else 1.15), m.ln*1.05*st, f*(1.0 if D_ < 400 else 1.6), T, seed); c.fl.append((p-g*m.ln*1.4, 700*m.inten*f, (1, 0.7, 0.4)))
def missiles2(c, T):
    ms = allmsl()
    for i, m in enumerate(ms): fly(c, m, T, 11+i*5)
    for e in B.MSL:      # 直升机发射的一下
        t = T-e["T"]
        if 0 <= t < 0.7: g0 = UN[e["who"]].hull(e["T"])[:3, 1]; q0 = e["muz"]; glowball(c, q0-g0*0.6, 0.30, (1, 0.76, 0.46), 16*math.exp(-(t/0.10)**2)); glowball(c, q0-g0*0.6, 1.7, (1, 0.70, 0.40), 0.5*math.exp(-(t/0.12)**2)); puffs(c, q0-g0[None]*np.linspace(0.5, 5, 12)[:, None], np.full(12, t+0.05), 0.35, 1.8, WHITE, 0.5*math.exp(-t/0.5), 1.4, seed=20+e["n"]); c.fl.append((q0-g0*1.2, 900*math.exp(-(t/0.1)**2), (1, 0.72, 0.42)))
    for i, T0 in enumerate(B.HQ):      # 红旗弹射：车顶一股灰白的气
        t = T-T0; m = ms[len(B.MSL)+i]; p0 = m.P(0)
        if 0 <= t < 4.5: n = 16; z = np.linspace(0.0, 1.0, n); puffs(c, p0[None]+np.stack([WN[0]*t*0.7*z+0.4*np.sin(z*9+i), 0.4*np.cos(z*7+i), z*(3.0+5.0*(1-math.exp(-t/0.5)))], 1), np.full(n, t+0.05), 0.55, 2.0, (0.66, 0.65, 0.63), 0.42*math.exp(-t/1.1), 4.6, seed=31+i*17)
        if m.ign-0.20 < t < m.ign+0.30:      # 点火前弹头侧面几下小喷口，把弹身拨过去
            e = t-m.ign+0.20; q = m.P(t)-np.array([0, 0, 0.45]); h = m.P(m.ign+0.6)-m.P(m.ign); h = -np.array([h[0], h[1], 0])/max(np.linalg.norm(h[:2]), 1e-6); c.lines([q], [q+h*min(1.6, 14*e)], tuple(np.array(WHITE)*(c.sun_rgb*0.5+c.sky_rgb*0.7)), 0.16+0.5*e, 0.55*math.exp(-e/0.16), fade=(1.0, 0.0), mode=1)
        if 0 <= t-m.ign < 2.6: e = t-m.ign; q = m.P(m.ign)-np.array([0, 0, 3.2]); r_ = np.random.RandomState(5+i); o = r_.randn(14, 3)*np.array([0.55, 0.55, 0.5]); puffs(c, q+o*(1+2.2*(1-math.exp(-e/0.35)))-np.array([0, 0, 1.0])*(1-math.exp(-e/0.4))*2.2+WN*0.8*e, np.full(14, e+0.04), 0.35, 1.7, (0.66, 0.65, 0.63), 0.40*math.exp(-e/0.9), 2.8, seed=61+i*9)
        if t-m.ign > 0 and t-m.ign < 0.25: q = m.P(m.ign); glowball(c, q-np.array([0, 0, 3.0]), 0.42, (1, 0.80, 0.50), 15*math.exp(-((t-m.ign)/0.07)**2)); c.fl.append((q-np.array([0, 0, 3.0]), 5200*math.exp(-((t-m.ign)/0.08)**2), (1, 0.72, 0.42)))
    t = T-B.HQ2[0]
    if 0 <= t < 6: x, y = B.HQ2[1]; p = ms[-1].P(99); c.explosion(1+t*30*1.5, p, 7.0, 1.3, sig=0.8, alb=(0.34, 0.27, 0.20), fire=3.0*math.exp(-(t/0.18)**2), shadow=0.4, glow=1.0*math.exp(-t/0.12), cool=float(1-0.9*ss(t, 0.15, 0.7)), colors=FIREBALL, base=0.5); chunks(c, B.HQ2[0], p, 160, 8, 40, 2.6, 77, col=(0.30, 0.22, 0.16), w=0.12, up=0.8)
class KaWreck:
    """卡-52 掉下来以后烧着的残骸"""
    uid = "KW"; seed = 7; dead = (109.45, "burn"); K = dict(half=(3.3, 8.0, 3.0))
    def hull(s, T): M = np.array(UN["KA1"].pose(109.6)); q = np.eye(4); q[:3, 3] = [M[0, 3], M[1, 3], float(land()(M[0, 3], M[1, 3]))]; return q
KW = KaWreck()
def kafall(c, T):
    t = T-B.KADOWN; K = UN["KA1"]
    if t < 0: return
    if t > 4.7:
        p = KW.hull(0)[:3, 3]
        if inview(c, p+np.array([-50, 14, 40]), 130): plume(c, KW, T, ppm(c, p))
        if t < 11 and inview(c, p, 60): d = t-4.85; (c.explosion(1+max(d, 0)*30*0.9, p, 15, 0.4, sig=0.9, alb=(0.10, 0.09, 0.08), fire=4.0*math.exp(-(max(d, 0)/0.6)**2), shadow=0.6, glow=1.2*math.exp(-max(d, 0)/0.4), cool=float(1-0.9*ss(d, 0.5, 1.8)), colors=FIREBALL, base=1.0) if d > 0 else None)
        return
    M = np.array(K.pose(B.KADOWN-1e-3)); d = M[:3, 3]-UN["H1"].pos(B.KADOWN); d /= np.linalg.norm(d); p = ap(M, (0, -2.6, 2.6)); airburst(c, T, B.KADOWN, p-d*1.2, np.zeros(3), 15.5, 3, d+np.array([0, 0, 0.4])); at = lambda x: ap(np.array(K.pose(B.KADOWN+1e-3+x)), (0, -3.0, 2.5)); v = (at(t+0.02)-at(max(t-0.02, 0)))/(0.04 if t > 0.02 else 0.02+t)
    tt = np.linspace(0, t, 76); P = np.array([at(x) for x in tt]); age = t-tt; P = P+WN[None]*age[:, None]*0.8; tube(c, P, 0.95+2.5*np.sqrt(age), np.exp(-age/8)*np.clip((age-0.10)*6, 0, 1), (0.050, 0.046, 0.042), sig=1.45, seed=9); slip(c, T, P[-1], v+np.array([0, 0, -3.0]), t, 0.80, 3)
    tl, T1 = K.parts()["tail"]; Q = np.array([ap(tl(B.KADOWN+x), (0, -4.2, 2.0)) for x in tt]); Q = Q+WN[None]*age[:, None]*0.8; tube(c, Q, 0.35+0.95*np.sqrt(age), 0.8*np.exp(-age/2.2)*np.clip((age-0.05)*8, 0, 1)*np.clip((2.2-tt)/0.8, 0, 1), (0.075, 0.070, 0.066), sig=1.2, seed=12)
def blast(c, T, uid, T0):
    """铠甲箱子里的导弹跟着炸：接连四下，有两枚带着火窜出去"""
    u = UN[uid]; t = T-T0
    if t < 0 or t > 14: return
    rs = np.random.RandomState(4 if uid == "P2" else 9); base = lambda x: ap(u.hull(x), (0, -2.1, 3.0))
    kz = 1.0 if uid == "P2" else 1.75
    for i, (dt, s, al) in enumerate(((0.0, 7.0, 0.14), (0.24, 5.0, 0.11), (0.55, 7.5, 0.10), (1.0, 5.5, 0.12))):
        s *= kz; d = t-dt; q = base(T0+dt+min(max(d, 0), 0.25))+rs.uniform(-1, 1, 3)*np.array([1.0, 1.3, 0.5])
        if d < 0: continue
        if d < 5.5: c.explosion(1+d*30*1.25, q, s, i*1.7, sig=1.0, alb=(al*1.1, al, al*0.92), fire=2.6*math.exp(-(d/0.42)**2), shadow=0.6, glow=0.8*math.exp(-d/0.22), cool=float(1-0.9*ss(d, 0.3, 1.2)), colors=FIREBALL, base=0.8)
        if d < 0.2: glowball(c, q, 0.5, (1, 0.80, 0.52), 14*math.exp(-(d/0.045)**2)); glowball(c, q, 3.2, (1, 0.64, 0.32), 0.8*math.exp(-(d/0.06)**2)); c.fl.append((q+np.array([0, 0, 1]), 5200*math.exp(-(d/0.07)**2), (1, 0.68, 0.38)))
        sparks(c, T0+dt, q, int(110*kz**2), 12, 70*kz**0.5, 0.7*kz**0.5, np.array([0, 0, 1.0]), 1.0, 60+i, w=0.014*kz, drag=2.0, inten=0.7); chunks(c, T0+dt, q, 80, 8, 40, 3.0, 80+i, col=(0.07, 0.066, 0.06), w=0.07, up=0.7, floor=float(land()(q[0], q[1])))
    p = base(T0+0.4)
    for i, (dt, az, el, v) in enumerate(((0.30, 1.15, 0.50, 46.0), (0.80, 2.5, 0.75, 38.0))):
        d = t-dt
        if d < 0.02 or d > 9: continue
        D_ = np.array([math.cos(az)*math.cos(el), math.sin(az)*math.cos(el), math.sin(el)]); b_ = np.cross(D_, [0, 0, 1.0]); b_ /= np.linalg.norm(b_); n_ = np.cross(D_, b_); L_ = 1.7
        def P(x): return p+D_*v*x*(1-0.12*x)+(b_*np.sin(x*9+i)+n_*np.cos(x*9+i))*1.3*x+np.array([0, 0, -4.9*x*x*0.55])
        x1 = min(d, L_); tt = np.linspace(0, x1, 60); Q = np.array([P(x) for x in tt]); ag = d-tt; Q = Q+WN[None]*ag[:, None]*0.8; tube(c, Q, 0.16+0.60*np.sqrt(ag), 0.9*np.exp(-ag/1.3)*np.clip(ag*20, 0, 1), (0.62, 0.60, 0.57), sig=1.1, seed=40+i) if d < 5 else None
        if d < L_: q = P(d); g = P(d)-P(d-0.015); g /= np.linalg.norm(g); c.lines([q-g*2.6], [q], (13, 7, 3), 0.22, 1.3, fade=(0.0, 1.0)); glowball(c, q-g*1.2, 0.35, (1, 0.72, 0.42), 14); c.fl.append((q, 700, (1, 0.7, 0.4)))
def wash(q, sd):
    """模拟盒子是方的：吹起来的沙收成一圈毛边的圆"""
    nz, ny, nx = q["d"].shape; X = np.linspace(-1, 1, nx)[None]; Y = np.linspace(-1, 1, ny)[:, None]; n = 0.5*np.sin(5*X+sd)+0.5*np.sin(6*Y-1.7*sd)+0.35*np.sin(9*X-7*Y+2.3*sd); return dict(q, d=(q["d"]*(1-ss(np.hypot(X, Y)+0.08*n, 0.40, 0.95))[None]).astype(np.float32))
def helis(c, T):
    """旋翼下洗：悬停时一圈沙罩在底下；飞得快的时候沙留在后面的地上，一路散掉"""
    for i, k_ in enumerate(("Z1", "Z2", "Z3", "Z4", "KA1", "KA2")):
        if (i < 4) != (T > 200) or (i == 4 and T > B.KADOWN): continue
        H = UN[k_]; spd = lambda x: float(np.linalg.norm(H.p(x+0.1)-H.p(x-0.1))*5); D_ = sim("downwash"); p = H.p(T); z = float(land()(p[0], p[1])); f = (1-ss(p[2]-z, 11, 32))*(1-ss(spd(T), 7, 14))*ss(np.linalg.norm(p-c.ro), 38, 95)
        if f > 0.03 and inview(c, p, 34): c.vol(wash(D_.at(T*24+i*37, loop=20, soft=0.2), i+1), (p[0], p[1], z-0.1), np.eye(3), 0.20*float(f), DUSTC, shadow=0.35)
        for k in range(int(math.floor((T-3.6)/0.4)), int(math.floor(T/0.4))+1):
            Tk = k*0.4; a = T-Tk; p = H.p(Tk); z = float(land()(p[0], p[1])); f = (1-ss(p[2]-z, 11, 32))*ss(spd(Tk), 7, 14)*ss(a, 0, 0.35)*(1-ss(a, 0.8, 3.6))*ss(np.linalg.norm(p-c.ro), 24, 60)
            if f < 0.04 or not inview(c, p, 34): continue
            q = wash(D_.at(a*22+12+k*7, loop=20, soft=0.2), k*1.3+i); g = 1+0.20*a; c.vol(dict(q, h=q["h"]*g, lo=np.asarray(q["lo"])*g), np.array([p[0], p[1], z-0.1])+WN*0.7*a, R2(k*2.1), 0.085*float(f)/g, DUSTC, shadow=0.3)
def autocannon(c, T, S):
    """BMPT 双 30 毫米炮：短点射压住沙沿，掩护另外两辆掉头"""
    u = UN["V6"]
    for a, b in B.BURST:
        for i in range(int((b-a)*9.5)):
            T0 = a+i/9.5; t = T-T0
            if t < -0.01 or t > 2.6: continue
            P = u.pose(T0)["gun"]; sd = 0.15 if i % 2 else -0.17; m = ap(P, (sd, 2.55, -0.05)); g = P[:3, 1]; r = np.random.RandomState(i+int(a)); g = g+r.randn(3)*0.0016; g /= np.linalg.norm(g)
            if t < 0.05: glowball(c, m+g*0.5, 0.42, (1, 0.72, 0.4), 46*math.exp(-(t/0.022)**2)); c.fl.append((m+g*0.8, 420*math.exp(-(max(t, 0)/0.03)**2), (1, 0.65, 0.35)))
            if t < 1.5: puffs(c, [m+g*(0.8+2*t)], np.array([t]), 0.18, 0.9, (0.55, 0.53, 0.5), 0.22, 1.4, seed=i)
            d = 960*t*(1-0.12*t); c.lines([m+g*max(0, d-16)], [m+g*d], (10, 3.2, 1.2), max(0.05, np.linalg.norm(m+g*d-c.ro)*c.tx*2/c.W*1.2), 1.2, fade=(0.0, 1.0))
def idle(c, u, T, dens=1.0):
    M = u.hull(T); f = -M[:3, 1]; h = np.array([f[0], f[1], 0]); c.vol(sim("exhaust").at(24+(T*24+u.seed*11) % 34), ap(M, (-1.25, -3.6, -0.33)), dirR(h), 0.9*dens, (0.20, 0.19, 0.18), shadow=0.0)
def relight(c, N, A):
    """炮口、爆炸的光照到周围：按每个像素的位置、朝向、本来的颜色算"""
    if not c.fl: return
    P, _ = world(c)
    for p, I, col in c.fl:
        if I < 1: continue
        d = np.asarray(p, np.float32)-P; r2 = (d*d).sum(-1)+0.6; q = I/r2; q = q/(1+q/34.0); ok = (q > 0.02) & (c.S < 0.9)      # 火球不是一个点：贴得再近也有个上限，照不成一片死白
        if not ok.any(): continue
        l = d[ok]/np.sqrt(r2[ok])[:, None]; n = N[ok]; cs = np.clip((l*n).sum(-1), 0, 1)*0.9+0.1; add = np.zeros(q.shape, np.float32); add[ok] = q[ok]*cs*0.16; add = cv2.GaussianBlur(np.minimum(add, cv2.medianBlur(add, 5)*1.5+0.002), (0, 0), 0.8); c.C += A*(add*(c.S < 0.9))[..., None]*np.array(col, np.float32)      # 桨叶拖影边上的深度是花的，单个跳出来的亮点压掉

# ================================================================ 每一帧
CFG = dict(beta=0.000135, hs=170.0, z0=0.0, amb=0.86, k=1.0, scat=0.20, g=0.62, warm=(0.0, 0.0, 0.0), ex=0.55, gain=(1.02, 1.0, 0.975), sat=1.18, power=1.26, off=0.0, bloom=0.06, streak=0.004, vig=0.26, grain=0.0075, split=0.55, ca=0.0004)
OV_ = {"s36": dict(ex=0.42, beta=0.0002, hs=90.0, amb=0.55, scat=0.8, g=0.74, power=1.32, sat=1.18), "s01": dict(beta=0.00011, hs=420.0), "s20": dict(beta=0.00011, hs=420.0), "s23": dict(beta=0.00009, hs=500.0), "s14": dict(beta=0.00014)}
for k_ in ("h05", "h01"): OV_[k_] = dict(beta=0.00012, hs=260.0)
for k_ in ("s07", "s09", "s12", "s15", "s17", "s28", "s34"): OV_[k_] = dict(vig=0.0, streak=0.0, grain=0.010, split=0.0, ca=0.0010, sat=1.06, bloom=0.05, power=1.24)
def compose(S, t, q, i):
    C, M, N, A = q["C"], q["M"], q["N"], q["A"]; H, W = M.shape; C, D, SK = comp.load(None, None, (C, M)); T = S.T(t); Mc, ln = S.cam(t); cf = dict(CFG, **OV_.get(S.name, {})); az, el = (232.0, 14.0) if S.sun is None else S.sun; sv = [math.cos(rad(el))*math.cos(rad(az)), math.cos(rad(el))*math.sin(rad(az)), math.sin(rad(el))]; m = dict(cam=np.array(Mc).tolist(), lens=ln, tanx=18.0/ln, tany=18.0/ln*H/W, sun=sv, t=T)
    if S.fstop: m["fstop"] = S.fstop; m["focus"] = S.focus(t)
    us = {k: UN[k] for k in S.units}; k = 0
    for u in us.values():
        if np.linalg.norm(u.pos(T)-np.array(Mc.translation)) < 90: m[f"rig{k}"] = dict(hull=u.hull(T).tolist(), u=0.0, v=u.v(T)); k += 1
    c = Ctx(C.copy(), D, m, S.sky, S.sun_e, S.sun_c, T, W, H); c.S = SK; c.after = []; c.fl = []; c.veil = None; c.hz_args = (cf["beta"], cf["hs"], cf["z0"], hzc(c.K["hz"], 2.4), c.th0, c.sunv, c.sun_rgb*cf["scat"], cf["g"], cf["amb"]*cf["k"], np.array(cf["warm"], float)); c.cf = cf; c.S_ = S; c.tl = t; c.N = N; c.land = land()
    if comp.FINE[0] and "M0" in q: c.fineedge(q["M0"]*MF, q["Z"]*MF, cv2.dilate((np.abs(q["M"]-q["M0"]) > 1e-7).astype(np.uint8), np.ones((5, 5), np.uint8)) > 0)
    if comp.FINE[0]:      # 地面哪里在影子里：画面颜色除以本来的颜色就是照到多少光
        W_ = np.array([0.3, 0.59, 0.11], np.float32); E_ = (C@W_)/np.maximum(A@W_, 0.03); g_ = (N[..., 2] > 0.8) & (M*MF < 70); c.lit = None
        if g_.sum() > 2000: E_ = cv2.GaussianBlur(np.minimum(E_, np.percentile(E_[g_], 99)), (0, 0), 1.6*c.k)/float(np.percentile(E_[g_], 90)); c.lit = (0.22+0.78*ss(E_, 0.30, 0.80)).astype(np.float32)
    if comp.FINE[0]:
        for k, u in UN.items():
            if k[0] == "Z" and k[1:].isdigit() or k[:2] == "KA" or k == "DRONE":
                try: p = np.array(u.hull(T) if hasattr(u, "hull") else u.pose(T))[:3, 3]
                except Exception: continue
                if np.linalg.norm(p-c.ro) < 260 and inview(c, p, 9): c.thin(p+np.array([0, 0, 1.2]), 9.0, 1.1 if k != "DRONE" else 0.9)
    late, gl, pf = [], [], []; ol = c.lines; c.lines = lambda *a, **kk: late.append((a, kk)); G = globals(); og, op = G["glowball"], G["puffs"]; G["glowball"] = lambda c_, *a, **kk: gl.append((a, kk)); G["puffs"] = lambda c_, *a, **kk: pf.append((a, kk))
    try: effects(c, S, T, us)
    finally: G["glowball"], G["puffs"] = og, op; c.lines = ol
    relight(c, N, A); a_ = (c.ro, c.right, c.up, c.fwd, c.tx, c.ty, *c.hz_args)
    def haze2(C_, D_): B_ = C_.copy(); _haze(C_, D_, *a_); _haze(B_, np.full_like(D_, MF), *a_); C_ += (B_-C_)*c.S[..., None]
    t0 = time.time(); c.run_vols(haze2); t1 = time.time(); [op(c, *a, **kk) for a, kk in pf]; [g() for g in c.after]; [og(c, *a, **kk) for a, kk in gl]; [c.lines(*a, **kk) for a, kk in late]; [g() for g in getattr(c, "fine", [])]; C = veil(c, c.C); f = POST.get(S.name) or (heat if S.plate else None); C = f(c, C) if f else C; C = bloom(C, c.k, cf["bloom"], cf["streak"]); y = finish(c, C, cf["ex"], cf["gain"], cf["sat"], cf["power"], cf["off"], cf["split"], cf["vig"], cf["grain"], cf["ca"], seed=i); y = y if not S.sight else SIGHT[S.sight["fam"]](c, y, S, t); return y, (len(c.q), round(t1-t0, 1))
def veil(c, C):
    """自己炮口的烟盖在镜子前面：翻滚着往左（下风）散开"""
    if c.veil is None: return C
    a, fl, d = c.veil; x = c.X*1.78*3.1+d*5.5; y = c.Y*3.1-d*0.6; n = 0.55*noise2(x*6+11, y*6+5+d*4)+0.30*noise2(x*14+3+d*6, y*14)+0.15*noise2(x*34, y*34+d*20); k = np.clip(a*(0.55+0.95*n)+(a-0.55)*1.1*(a > 0.55), 0, 0.985)*np.clip(1.25-0.25*(c.X*1.78+1)*min(d*2.2, 1.0)*(1 if d > 0.15 else 0), 0, 1)
    col = np.array([0.66, 0.60, 0.52], np.float32)*(c.sun_rgb*0.55+c.sky_rgb*0.75)*(0.72+0.5*n)[..., None]; C = C*(1-k[..., None])+col*k[..., None]; return (C+fl*np.array([1.0, 0.72, 0.42], np.float32)*np.exp(-((c.X*1.78)**2+(c.Y+0.25)**2)/1.4)[..., None]).astype(np.float32)
def ppm(c, p):
    """那个地方一米占几个像素；在镜头后面的给 0"""
    v = np.asarray(p, float)-c.ro; z = float(v@c.fwd); return 0.0 if z < -60 else c.W/(2*c.tx*max(z, 3.0))
def inview(c, p, r):
    """半径 r 米的东西会不会进画面"""
    v = np.asarray(p, float)-c.ro; z = float(v@c.fwd)
    if z < -r: return False
    z = max(z, 0.5); return abs(v@c.right)-r*1.3 < z*c.tx*1.05+0.0*r and abs(v@c.up)-r*1.3 < z*c.ty*1.05
def effects(c, S, T, us):
    allu = {k: u for k, u in UN.items() if hasattr(u, "legs")}
    for k, u in allu.items():
        p = u.pos(T); m = ppm(c, p)
        if m <= 0: continue
        if k in us and inview(c, p-np.array([0, 0, 0]), 220) and m*7 > 0.3: dust(c, u, T, dens=0.30 if S.own == k else S.dustk)
        if u.dead and T > u.dead[0]+0.05 and inview(c, p+np.array([-60, 14, 45]), 130): plume(c, u, T, m)
        if k in us and m > 9 and abs(u.v(T)) < 0.6 and not (u.dead and T > u.dead[0]) and inview(c, p, 6): idle(c, u, T, 0.7)
    for e in EV:
        if e["T"]-0.1 < T < e["T"]+16 and inview(c, e["muz"], 30) or e["T"] <= T <= e["Th"]+0.05: shotfx(c, e, T, ppm(c, e["muz"]))
        if e["Th"]-0.1 < T < e["Th"]+14 and inview(c, e["hit"], 40): hitfx(c, e, T, ppm(c, e["hit"]))
    for e in B.MSL:
        if e["Th"]-0.1 < T < e["Th"]+14 and inview(c, e["hit"], 40): hitfx(c, e, T, ppm(c, e["hit"]))
    if S.name in ("s11", "p01"): [grenades(c, UN[k], T, UN[k].smoke[0], 9) for k in us if UN[k].smoke and inview(c, UN[k].pos(T), 60)]
    elif 4 < T < 126: smokewall(c, T)
    for id_, t_ in (("P2", 1.36), ("P1", 233.04)):
        if t_-0.05 < T < t_+14 and inview(c, UN[id_].pos(T), 60): blast(c, T, id_, t_)
    if 170 < T < 260: missiles(c, T, 1)
    if 95 < T < 160 or 350 < T < 400: missiles2(c, T)
    if B.KADOWN < T < 2000: kafall(c, T)
    if B.DRHIT-0.1 < T < B.DRHIT+30: dronefall(c, T)
    if 32 < T < 60 or 118 < T < 145 or 229 < T < 262 or 334 < T < 365: arty(c, T, 1)
    if 330 < T < 420 or 78 < T < 110: helis(c, T)
    if S.name == "s33": autocannon(c, T, S)
    f = AMB.get(S.name)
    if f: f(c)
def amb(near=2, far=260, a=0.4, sp=0.0, mo=0): return lambda c: (motes(c, mo, 2.4, seed=5) if mo else None, c.after.append(lambda: (blow(c, WN, a0=a, near=near, far=far), spindrift(c, sp, 0.7, -5.0*np.sign(float(np.array([1, 0, 0])@c.right)+1e-6), seed=3, line=crestline(c, win=0.12)) if sp else None)))
AMB = {"s35": amb(4, 400, 0.4), "k01": amb(3, 90, 0.45, mo=40), "p01": amb(2, 200, 0.4, mo=50), "n03": amb(3, 300, 0.45, mo=40), "h01": amb(2, 220, 0.4, mo=50), "h03": amb(1.5, 200, 0.45, mo=60), "h04": amb(1.5, 160, 0.45, mo=60), "h05": amb(3, 260, 0.35), "h06": amb(2, 260, 0.45, mo=40), "c02": amb(2, 260, 0.45, mo=60), "w01": amb(4, 260, 0.35), "s02": amb(3, 200, 0.35), "s03": amb(0.6, 60, 0.5, mo=60), "s05": amb(1.0, 220, 0.5, mo=70), "s06": amb(3, 150, 0.4), "s08": amb(20, 500, 0.4), "s11": amb(2, 200, 0.4, mo=60), "s13": amb(3, 150, 0.35), "s16": amb(1.5, 200, 0.4, mo=60), "s18": amb(1.5, 160, 0.4, mo=60), "s21": amb(1.5, 200, 0.5, mo=60), "s22": amb(1.5, 200, 0.35, mo=50), "s24": amb(1.5, 160, 0.35), "s27": amb(1.0, 160, 0.3, mo=60), "s29": amb(8, 400, 0.4), "s30": amb(2, 200, 0.4), "s33": amb(3, 300, 0.4), "s36": amb(1.5, 160, 0.45, mo=70)}
def heat(c, C, amp=1.0): return shimmer(c, C, ss(c.dist, 300, 1500).astype(np.float32)*(0.30+0.70*(c.dist < 0.9*MF)), amp*1.25, 0.8, 0.8)
def h2(a, near, far): return lambda c, C: shimmer(c, C, ss(c.dist, near, far).astype(np.float32)*(0.30+0.70*(c.dist < 0.9*MF)), a, 1.0, 0.9)
POST = {"s08": h2(1.2, 80, 300), "s26": h2(1.0, 60, 220), "s29": h2(1.0, 80, 260), "s32": h2(0.9, 60, 240)}

# ================================================================ 瞄准镜（照游戏里最新的两只，1080 屏高的尺寸）
GLOW = np.array([189, 255, 168], np.float32)/255; GRN = np.array([132, 214, 120], np.float32)/255; MONO = "JetBrainsMono"
def lens_glass(c, y, R, tint, con=0.08, z=1.0):
    """目镜：圆边、边上压暗、一圈很细的色边、几粒灰"""
    W, H = c.W, c.H; k = H/1080*z; X = (c.X*0.5+0.5)*W-W/2; Y = (0.5-c.Y*0.5)*H-H/2; r = np.sqrt(X*X+Y*Y); m = 1-ss(r, R-4*k, R+3*k); v = 1-0.40*ss(r, R*0.72, R)**1.7; y = np.clip((y-0.5)*(1+con)+0.5, 0, 1)*np.array(tint, np.float32); y = y*(m*v)[..., None]
    for sx, sy, sw, sh_, a in ((604, 680, 75, 45, 24), (1252, 335, 32, 43, -15), (1414, 616, 108, 59, 70), (830, 216, 24, 19, 0), (1057, 832, 59, 95, 38)): ca, sa = math.cos(rad(a)), math.sin(rad(a)); u = X-(sx-960)*k; w = Y-(sy-540)*k; e = np.exp(-(((u*ca+w*sa)/(sw*0.5*k))**2+((-u*sa+w*ca)/(sh_*0.5*k))**2)); y = y*(1-0.055*e)[..., None]
    y = y+np.exp(-((r-R+6*k)/(3.0*k))**2)[..., None]*np.array([0.03, 0.05, 0.075], np.float32)*0.8+np.exp(-((r-R+11*k)/(3.0*k))**2)[..., None]*np.array([0.045, 0.026, 0.008], np.float32)*0.8; return y+(1-m)[..., None]*0.006, m
def drop(v0, R): return 9.8*R/(2*v0*v0)*(1+0.10*R/1000)*6000/(2*math.pi)      # 某个距离的下降量（密位）
def rangefor(S, T):
    """激光测到的距离：指着的那辆车；没测是 None"""
    L = LASE.get(S.name)
    if not L or T < L[0]: return None
    k = [x for x in L if x <= T][-1]; u = UN[S.sight["uid"]]; tg = LTGT[S.name]; p = UN[tg].pos(k, 1.2) if isinstance(tg, str) else np.array(tg); return k, float(np.linalg.norm(p-u.eye(k)))
LASE = {"s07": [-7.6, -6.1], "s09": [-6.1], "s15": [45.3], "s28": [321.9, 322.9], "s34": [394.6, 396.2], "s12": [5.95], "s17": [51.6]}; LTGT = {"s07": "R1", "s09": "R1", "s15": "R2", "s28": "F10", "s34": "R4", "s12": (35.0, 15.0, 17.5), "s17": (35.0, 5.0, 18.0)}
def ui_film(c, y, S, t):
    """99A 炮长镜：荧光绿细线，读数写在目镜外的黑边上"""
    W, H = c.W, c.H; z_ = S.sight["push"](t); k0 = H/1080; k = k0*z_; T = c.t; cx, cy = W/2, H/2; mag = S.sight["mag"](t); mil = 0.06/(shots2.fovof(mag))*H*z_; R = 0.552*H*z_; P = Pen(W, H); D = Pen(W, H); L = P.line; cn = "sans500"; u = UN[S.sight["uid"]]
    P.d.rectangle([(cx-2*k)*2, (cy-2*k)*2, (cx+2*k)*2, (cy+2*k)*2], fill=255); [L(cx+s*20*k, cy, cx+s*54*k, cy, 2*k) for s in (-1, 1)]; L(cx, cy+20*k, cx, cy+46*k, 2*k); [L(cx+s*72*k, cy, cx+s*400*k, cy, 1.0*k) for s in (-1, 1)]; stp, big = next(((a, b) for a, b in ((0.5, 2), (1, 5), (2, 5), (5, 2), (10, 5), (20, 5)) if a*mil >= max(6, 9*k)), (50, 2)); n = 1
    while n*stp*mil < 400*k:
        x = n*stp*mil; g = n % big == 0
        if x > 72*k:
            for s in (-1, 1): L(cx+s*x, cy-(11 if g else 6)*k, cx+s*x, cy+(11 if g else 6)*0.2*k, 1.0*k)
            if g and big*stp*mil >= 26*k: [P.text(cx+s*x, cy+19*k, f"{n*stp:g}", JBM, 13*k, 1.0, "mm") for s in (-1, 1)]
        n += 1
    rg = rangefor(S, T); R0 = rg[1] if rg else 0.0
    for r in range(500, 4001, 500):
        dy = (drop(1720, r)-drop(1720, R0))*mil
        if r <= R0+120 or dy < 60*k or dy > 330*k: continue
        w = (7 if (r//500) % 2 == 0 else 13)*k; L(cx-w, cy+dy, cx+w, cy+dy, 1.0*k); P.text(cx+24*k, cy+dy, f"{r//100}", JBM, 13*k, 1.0, "lm")
    f = np.array(c.fwd); brg = (90-math.degrees(math.atan2(f[1], f[0]))) % 360; el = math.degrees(math.asin(f[2])); xl, xr = cx-(W/2-118*k0)*z_, cx+(W/2-118*k0)*z_
    yy = lambda v: cy+(v-540)*k
    def row(x, y0, lab, val, an, mono=True, a=1.0): y0 = yy(y0/k); D.text(x, y0+11.5*k, lab, cn, 17*k, 0.62, an+"m"); D.text(x, y0+41.5*k, val, JBM if mono else cn, 29*k, a, an+"m")
    fired = [e["T"] for e in u.fires if e["T"] <= T]; rl = fired and T-fired[-1] < 7.0; row(xl, 333.5*k, "方位", f"{brg:05.1f}°", "l"); row(xl, 425.5*k, "俯仰", f"{el:+.2f}°", "l"); row(xl, 517.5*k, "倍率", f"×{mag:g}", "l"); D.text(xl, yy(643), "昼光", cn, 21*k, 1.0, "lm"); D.text(xl, yy(677), "稳定", cn, 21*k, 1.0, "lm")
    lz = rg is not None and T-rg[0] < 0.18; row(xr, 333.5*k, "测距  米", "----" if rg is None else f"{int(round(R0)):04d}" if not lz else f"{np.random.RandomState(int(abs(T)*24)+7).randint(1000, 3000):04d}", "r", True); row(xr, 425.5*k, "弹种", "穿甲弹", "r", False); row(xr, 517.5*k, "待发", f"{7.0-(T-fired[-1]):.1f}" if rl else "就绪", "r", bool(rl))
    if lz: D.text(xr, yy(643), "激光", cn, 21*k, 1.0, "rm"); P.arc(cx, cy, 46*k, 0, 360, 1.6*k, 0.9)
    y, m = lens_glass(c, y, R, (0.91, 0.9216, 0.902), z=z_); A = P.get()*m; o = np.clip(A+D.get(), 0, 1); hl = cv2.GaussianBlur(o, (0, 0), 5*k)*0.50+cv2.GaussianBlur(o, (0, 0), 1.4*k)*0.32; sh = cv2.GaussianBlur(A, (0, 0), 2.0*k)*0.45; j = 1+0.012*wob(T, 9, 6); y = y*(1-np.clip(sh, 0, 0.55))[..., None]; y = y*(1-o*0.90)[..., None]+(o*0.95*j)[..., None]*GLOW+hl[..., None]*GLOW*np.array([0.5, 1.0, 0.55], np.float32)*0.38; return np.clip(y, 0, 1)
def ui_sosna(c, y, S, t):
    """T-90M 炮长镜：黑线分划、底下一行绿字"""
    W, H = c.W, c.H; z_ = S.sight["push"](t); k = H/1080*z_; T = c.t; cx, cy = W/2, H/2; mag = S.sight["mag"](t); mil = 0.06/(shots2.fovof(mag))*H*z_; R = 0.83*H*z_; yt = cy+313*k; B_ = Pen(W, H); G_ = Pen(W, H); u = UN[S.sight["uid"]]; hi = mag > 8; L = B_.line
    if hi: a = 81*k; L(cx, cy-1*k, cx-22*k, cy+46*k, 5.5*k); L(cx, cy-1*k, cx+22*k, cy+46*k, 5.5*k)
    else: L(cx, cy, cx-14*k, cy+30*k, 3.6*k); L(cx, cy, cx+14*k, cy+30*k, 3.6*k)
    for s in (-1, 1):
        for x0, x1 in (((75, 170), (227, 322), (397, 454)) if hi else ((33, 73), (97, 138), (170, 194))): L(cx+s*x0*k, cy, cx+s*x1*k, cy, 1.6*k)
        L(cx+s*(322 if hi else 138)*k, cy-10*k, cx+s*(322 if hi else 138)*k, cy+10*k, 1.6*k)
        for x in ((151, 227, 303) if hi else (65, 97, 130)): L(cx+s*x*k, cy+6*k, cx+s*x*k, cy+15*k, 1.4*k)
    rg = rangefor(S, T); lz = rg is not None and T-rg[0] < 0.18; fired = [e["T"] for e in u.fires if e["T"] <= T]; rl = fired and T-fired[-1] < 7.5; f = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"; G_.text(cx, yt, "БР  "+("----" if rg is None else f"{np.random.RandomState(int(abs(T)*24)+7).randint(1000, 3000):04d}" if lz else f"{int(round(rg[1]/10)*10):04d}"), f, 32*k, 1.0, "mm"); G_.text(cx-231*k, yt, f"×{mag:g}", f, 26*k, 1.0, "mm"); G_.text(cx+231*k, yt, "АВТ", f, 26*k, 1.0, "mm")
    w = 34.5*k*(1.0 if not rl else (T-fired[-1])/7.5); G_.d.rectangle([(cx-w)*2, (yt+35*k)*2, (cx+w)*2, (yt+39*k)*2], fill=255)
    y, m = lens_glass(c, y, R, (0.91, 0.9216, 0.902), z=z_); X = (c.X*0.5+0.5)*W-cx; Y = (0.5-c.Y*0.5)*H-yt; y = y*(1-0.42*np.exp(-((X/(172*k))**2+(Y/(58*k))**2)))[..., None]; a = B_.get(); y = y*(1-a*0.94)[..., None]+(a*0.94)[..., None]*0.032; o = G_.get(); hl = cv2.GaussianBlur(o, (0, 0), 5*k)*0.4+cv2.GaussianBlur(o, (0, 0), 1.4*k)*0.3; return np.clip(y*(1-o*0.9)[..., None]+(o*0.95)[..., None]*GRN+hl[..., None]*GRN*0.35, 0, 1)
SIGHT = {"film": ui_film, "sosna": ui_sosna}; JBM = fx.JB
def avail():
    """还能用多少内存（容器给这组进程的上限减去已经占的）"""
    try: d = "/sys/fs/cgroup/memory"+next(l.split(":")[2].strip() for l in open("/proc/self/cgroup") if ":memory:" in l); return int(open(d+"/memory.limit_in_bytes").read())-int(next(l.split()[1] for l in open(d+"/memory.stat") if l.startswith("total_rss ")))
    except Exception: return int(next(l.split()[1] for l in open("/proc/meminfo") if l.startswith("MemAvailable")))*1024
def breathe():
    """内存紧了先把缓存放掉，再等一等别的进程（不然系统会挑一个杀掉，白干）"""
    import ctypes; trim = lambda: ctypes.CDLL("libc.so.6").malloc_trim(0)
    if avail() < 3.0e9:
        for i, L in enumerate(V._LRU): L.clear(); V._use[i] = 0
        trim()
    for _ in range(50):
        if avail() > 1.6e9: break
        time.sleep(3); trim()
def main():
    import argparse; ap_ = argparse.ArgumentParser(); ap_.add_argument("shot"); ap_.add_argument("--src"); ap_.add_argument("--out"); ap_.add_argument("--frames"); ap_.add_argument("--th", type=int, default=4); ap_.add_argument("--w", type=int, default=1920); ap_.add_argument("--jpg", action="store_true"); ap_.add_argument("--fx", type=int, default=1); ap_.add_argument("--watch", action="store_true", help="一边渲一边合成：等着新的帧出来，合成完就删掉底图"); a = ap_.parse_args(); nb.set_num_threads(a.th); cv2.setNumThreads(a.th); S = shots2.SH[a.shot]
    if S.map: import mapui; return mapui.main(a)
    w = a.w; h = int(round(S.hgt*w/1920/2))*2; src = a.src or f"{F}/r2/{a.shot}"; out = a.out or f"{F}/c2/{a.shot}"; os.makedirs(out, exist_ok=True); fl = eval(a.frames) if a.frames else list(range(S.n))
    ex = lambda i: next((q for q in (f"{src}/{i:04d}.exr", f"{src}/{i:04d}.json") if os.path.exists(q)), None)
    for i in fl:
        o = f"{out}/{i:04d}."+("jpg" if a.jpg else "png")
        if a.watch and os.path.exists(o): continue
        while a.watch and ex(i) is None and not os.path.exists(f"{src}/done"): time.sleep(0.7)
        p = ex(i) or f"{src}/{i:04d}.exr"
        if not os.path.exists(p) or (not a.jpg and os.path.exists(o) and os.path.getmtime(o) > os.path.getmtime(p)): continue
        t0 = time.time(); q = base(S, src, i, w, h); t1 = time.time(); y, inf = compose(S, i/FPS, q, i); cv2.imwrite(o+".tmp."+o[-3:], (y[..., ::-1]*255+0.5).astype(np.uint8), [cv2.IMWRITE_JPEG_QUALITY, 92] if a.jpg else [cv2.IMWRITE_PNG_COMPRESSION, 3]); os.replace(o+".tmp."+o[-3:], o); print("COMP", a.shot, i, round(time.time()-t0, 1), "s 读", round(t1-t0, 1), "体积", inf, flush=True)
        if i % 4 == 0: import ctypes; ctypes.CDLL("libc.so.6").malloc_trim(0)      # 用过的内存还给系统（不还的话一百多帧能攒到 7 GB，被系统杀掉）
        if a.watch: breathe()
        import shutil
        if a.watch and shutil.disk_usage(src).free < 8e9: import glob; [os.remove(q) for q in glob.glob(f"{src}/{i:04d}_*.exr")+glob.glob(f"{src}/{i:04d}.exr")+[q for q in glob.glob(f"{src}/bg*.exr") if S.step and q[-8:-4].isdigit() and int(q[-8:-4]) < i-S.step] if os.path.exists(q)]
if __name__ == "__main__": main()
