"""每个镜头的后期特效：用 comp.py 的工具，把体积烟火、曳光、飞沙、热浪、光晕加到 Cycles 底图上。
FILM=.. python fx.py s05a --src <EXR 目录> --out <PNG 目录> [--frames "[..]"] [--jpg]"""
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from comp import *; from comp import _haze
from scipy.spatial import cKDTree
from scipy.ndimage import grey_closing
SAND = (0.63, 0.485, 0.325); SAND2 = (0.64, 0.475, 0.30); SMOKE = (0.62, 0.62, 0.62); SOOT = (0.075, 0.068, 0.062)
DAWN = "industrial_sunset_02_puresky_8k"; RISE = "rocky_ridge_puresky_8k"; DAY = "table_mountain_1_puresky_8k"; DUSK = "belfast_sunset_puresky_8k"
WIND = np.array([5.2, 1.4, 0.0])
def wob(t, seed=0, f=1.0, n=4):
    r = np.random.RandomState(seed); s = 0; a = 0
    for i in range(n): k = 0.6**i; s += k*math.sin(2*math.pi*f*(1.0+1.37*i)*t*(0.8+0.4*r.rand())+r.rand()*6.283); a += k
    return s/a*1.3

# ---------------- 沿路径弯曲、贴着地形的扬尘 ----------------
@nb.njit(cache=True, fastmath=True, parallel=True)
def _warp(src, sm, U, Vv, Z0, zs, slo, sh, od, om):
    nz, ny, nx = od.shape; sz, sy, sx = src.shape
    for j in nb.prange(ny):
        for i in range(nx):
            if U[j, i] > 900: continue
            x = (U[j, i]-slo[0])/sh-0.5; y = (Vv[j, i]-slo[1])/sh-0.5
            if x < 0 or y < 0 or x >= sx-1 or y >= sy-1: continue
            for k in range(nz):
                z = (zs[k]-Z0[j, i])/sh-0.5
                if z >= sz-1 or z < -1.6: continue
                z = max(z, 0.0); od[k, j, i] = V._tri(src, x, y, z); om[k, j, i] = V._tri(sm, x, y, z)
class Geo:
    def __init__(s, root): s.z = np.load(root+"/geo.npz") if os.path.exists(root+"/geo.npz") else None; s.kd = {}
    def uv(s, k, x, y):
        p = s.z[f"p{k}"].astype(float); a = s.z[f"a{k}"].astype(float)
        if k not in s.kd: s.kd[k] = cKDTree(p)
        d, i = s.kd[k].query(np.stack([x.ravel(), y.ravel()], 1)); q = np.stack([x.ravel(), y.ravel()], 1)-p[i]; c, sn = np.cos(a[i]), np.sin(a[i]); du = q[:, 0]*c+q[:, 1]*sn; du = np.where((i == 0) | (i == len(p)-1), du, np.clip(du, -0.5, 0.5)); return (i*0.5+du).reshape(x.shape), (-q[:, 0]*sn+q[:, 1]*c).reshape(x.shape)
    def z0(s, k, u, v):
        g = s.z[f"z{k}"]; a = np.clip(u, 0, g.shape[0]-1.001); b = np.clip((v+14)/2, 0, g.shape[1]-1.001); return cv2.remap(g, b.astype(np.float32), a.astype(np.float32), cv2.INTER_LINEAR)
def trail(c, geo, k, dens=1.0, phase=0.0, alb=SAND, shadow=0.55, h=0.24, wid=15.0, back=43.5, speed=None, light=1.0, fr=None, clip_u=None, step=0.9):
    """第 k 辆车的扬尘。dens 是浓度倍数；clip_u：只画路程大于它的部分（刚起步时后面没有尘）"""
    r = c.m[f"rig{k}"]; M = np.array(r["hull"]); f = M[:3, 1].copy(); f[2] = 0; f /= np.linalg.norm(f); lft = np.array([-f[1], f[0], 0]); S = sim("trail"); q = S.at(c.t*24*(1 if speed is None else speed)+phase if fr is None else fr, loop=24); X = np.arange(-back, 5.6, h); Y = np.arange(-wid, wid+h, h); gx, gy = np.meshgrid(X, Y); wx = M[0, 3]+f[0]*gx+lft[0]*gy; wy = M[1, 3]+f[1]*gx+lft[1]*gy; u, v = geo.uv(k, wx, wy); z0 = geo.z0(k, u, v); U = u-r["u"]
    if clip_u is not None: dens_u = np.clip((u-clip_u)/4.0, 0, 1)
    zb = float(z0.min())-0.3; zs = np.arange(zb, float(z0.max())+8.6, h); od = np.zeros((len(zs), len(Y), len(X)), np.float32); om = np.zeros_like(od); _warp(q["d"], q["m"], U, v, z0, zs, np.asarray(S.lo, float), S.h, od, om); od *= (ss(wid-np.abs(gy), 0.2, 0.35*wid)*ss(gx+back, 0.2, 0.16*back)).astype(np.float32)[None]      # 模拟范围的边上淡出，不留一条直边
   
    if clip_u is not None: od *= dens_u.astype(np.float32)[None]
    R = np.stack([f, lft, [0, 0, 1.0]], 1); c.vol(dict(d=od, f=None, m=om, lo=np.array([-back, -wid, zb]), h=h), (M[0, 3], M[1, 3], 0.0), R, 0.36*dens, alb, SAND2, shadow=shadow, light=light, step=step, g=0.55)

# ---------------- 组合特效 ----------------
def ldir(g): a = math.atan2(g[1], g[0]); return euler(a)
def fire_ramp(k):
    t = np.linspace(0, 1, 64)[:, None]; k = np.array(k, float); return np.concatenate([np.interp(t, k[:, 0], k[:, c]) for c in (1, 2, 3)], 1).astype(np.float64)
GUNFIRE = fire_ramp([[0, 0, 0, 0], [0.08, 0.06, 0.005, 0], [0.25, 0.55, 0.085, 0.008], [0.5, 1.9, 0.50, 0.06], [0.75, 4.2, 1.45, 0.22], [1, 8.5, 3.9, 0.9]])
FIREBALL = fire_ramp([[0, 0, 0, 0], [0.05, 0.05, 0.007, 0], [0.15, 0.36, 0.075, 0.003], [0.32, 1.5, 0.50, 0.03], [0.55, 4.6, 2.05, 0.20], [0.80, 9.5, 5.6, 1.1], [1, 14, 9.4, 3.0]])
def gunfire(c, tf, m, g, fire=10.0, sig=1.0, seed=0, shadow=0.6, dust=1.0, tr=True, light=1.0, zf=0.0):
    """炮口：先放慢镜头模拟的头 0.06 秒，再接 24 帧/秒的部分"""
    dt = c.t-tf
    if dt < -0.5/FPS: return
    m = np.asarray(m, float); R = ldir(g); dt = max(dt, 0.004)
    v = sim("muzzle_slow", 1.0, dust, 1.0).at(min(dt*1500, 89)) if dt < 0.06 else sim("muzzle", 1.0, dust, 1.0).at((dt-0.06)*24)
    if zf > 0: z = v["lo"][2]+(np.arange(v["d"].shape[0])+0.5)*v["h"]; v = dict(v, d=v["d"]*(0.05+0.95*ss(z, 0.0, zf))[:, None, None].astype(np.float32))      # 模拟里的地面是平的，坡地上要把贴地那层压掉，不然底边是一条直线
    c.vol(v, m-np.array([0, 0, 2.15]), R, 0.75*sig, (0.52, 0.50, 0.47), SAND2, fire=0.55*fire*math.exp(-dt/0.12), shadow=shadow, glow=3.0*math.exp(-dt/0.05), light=light, colors=GUNFIRE)
    if dt < 0.12: glowball(c, m+np.asarray(g)*1.6, 1.3, (1, 0.66, 0.34), 26*math.exp(-(dt/0.045)**2)); glowball(c, m+np.asarray(g)*0.6, 0.35, (1, 0.85, 0.6), 160*math.exp(-(dt/0.03)**2))
    sparks(c, tf, m+np.asarray(g)*0.3, 70, 25, 150, 0.22, g, 0.16, seed, col=(10, 5.0, 1.8), w=0.010, drag=5.0)
    if tr: tracer(c, m, m+np.asarray(g)*900, dt*1700/900, L=28, w=0.06)
def boom(c, t0, pos, size, yaw=0.0, seed=0, alb=(0.42, 0.33, 0.235), fire=1.0, sig=1.0, speed=None, n=60, shadow=0.75, flash=1.0, floor=None, up=1.2, light=1.0, base=0.75):
    """沙地爆炸：GE 体积爆炸 + 起爆强光 + 飞溅沙石 + 火星"""
    dt = c.t-t0
    if dt < -0.5/FPS: return
    speed = float(np.clip(1.35*(14/size)**0.5, 1.0, 2.3)) if speed is None else speed; d = max(dt, 0.0); p = np.asarray(pos, float); c.explosion(1.0+d*30*speed, p, size, yaw, sig=sig, alb=alb, fire=fire*3.9*(0.40+0.60*math.exp(-(d/0.38)**2)), shadow=shadow, light=light, glow=1.2*math.exp(-d/0.25), cool=float(1-0.90*ss(d, 0.35, 1.75*(size/13)**0.5)), colors=FIREBALL, base=base)
    if d < 0.2: glowball(c, p+np.array([0, 0, size*0.12]), size*0.20, (1, 0.72, 0.42), 30*flash*math.exp(-(d/0.05)**2)); glowball(c, p+np.array([0, 0, size*0.10]), size*0.07, (1, 0.9, 0.72), 240*flash*math.exp(-(d/0.035)**2))
    chunks(c, t0, p+np.array([0, 0, 0.2]), n*2, 0.8*size, 3.2*size, 2.4, seed+1, w=0.0085*size, up=up, floor=floor); chunks(c, t0+0.02, p+np.array([0, 0, 0.2]), n*5, 0.5*size, 2.6*size, 1.7, seed+2, col=(0.20, 0.145, 0.09), w=0.0040*size, up=up*0.8, floor=floor); sparks(c, t0, p+np.array([0, 0, 0.4]), int(n*1.6), 1.5*size, 6.5*size, 0.60, (0, 0, 1), 0.9, seed+3, w=0.0011*size, inten=1.3)

# ---------------- 沙漠环境 ----------------
def world(c):
    if c.world is None: d = c.fwd+(c.X*c.tx)[..., None]*c.right+(c.Y*c.ty)[..., None]*c.up; d = (d/np.linalg.norm(d, axis=-1, keepdims=True)).astype(np.float32); c.dirs = d; c.world = (c.ro+d*c.dist[..., None]).astype(np.float32)
    return c.world, c.dirs
def low(c):
    """离地多高：贴地飘的沙只盖地面，灌木、石头露出来的部分不盖（只算法线不朝上的像素）"""
    if getattr(c, "lowm", None) is None:
        m = np.ones(c.dist.shape, np.float32); N = getattr(c, "N", None); f = getattr(c, "land", None)
        if N is not None and f is not None:
            ok = (c.dist < 110) & (cv2.erode(N[..., 2].astype(np.float32), np.ones((3, 3), np.uint8)) < 0.86)
            if ok.any(): P = world(c)[0][ok].astype(float); h = P[:, 2]-f(P[:, 0], P[:, 1]); m[ok] = np.exp(-(np.maximum(h-0.10, 0)/0.22)**1.5)
            k = max(3, int(9*c.k)) | 1; m = cv2.GaussianBlur(cv2.erode(m, np.ones((k, k), np.uint8)), (0, 0), 8.0*c.k)      # 灌木四周的距离是糊的：往外多让一点、再化开，看不出边
        c.lowm = m
    return c.lowm
def ground(c):
    """地面遮罩：把每辆车的包围盒抠掉"""
    if getattr(c, "gmask", None) is None:
        P, d = world(c); m = np.ones(P.shape[:2], np.float32)
        for k in range(12):
            r = c.m.get(f"rig{k}")
            if r is None: break
            M = np.array(r["hull"], np.float32); q = P-M[:3, 3]; near = np.abs(q).sum(-1) < 24
            if not near.any(): continue
            v = q[near]@M[:3, :3]; x, y, z = v.T; b = (np.abs(x) < 1.95) & (y > -4.4) & (y < 4.6) & (z > 0.12) & (z < 5.5) | (np.abs(x) < 3.6) & (np.abs(y) < 8.5) & (z > 1.35) & (z < 5.5); t = m[near]; t[b] = 0; m[near] = t
        c.gmask = cv2.GaussianBlur(cv2.erode(m, np.ones((3, 3), np.uint8)), (0, 0), 1.0)
    return c.gmask
def ph(cs, g): return (1-g*g)/(1+g*g-2*g*cs)**1.5
def dustlit(c, d, k=1.0): cs = d@c.sun; return np.array(SAND, np.float32)*(c.sun_rgb*(0.42+0.55*ph(cs, 0.55))[..., None]+c.sky_rgb*0.9)*k
def blow(c, wind=WIND, a0=0.5, H=0.30, near=1.5, far=260.0, sc=1.0, seed=0, thr=(0.50, 0.98)):
    """贴地流沙：顺风的细沙带，近处能看出一缕一缕，远处化成一层薄纱"""
    P, d = world(c); dz = -d[..., 2]; ok = (c.dist < far); th = np.maximum(dz, 0.055); a = math.atan2(wind[1], wind[0]); sp = math.hypot(*wind[:2]); u = P[..., 0]*math.cos(a)+P[..., 1]*math.sin(a); v = -P[..., 0]*math.sin(a)+P[..., 1]*math.cos(a); v = v+0.5*np.sin(u*0.17+c.t*1.3)+0.22*np.sin(u*0.47-c.t*2.1); t = c.t
    n = 0.50*noise2((u-sp*1.6*t)*0.42*sc+seed, v*2.2*sc)+0.32*noise2((u-sp*2.1*t)*1.1*sc+40+seed, v*5.5*sc+9)+0.18*noise2((u-sp*2.4*t)*3*sc+90, v*13*sc); g = noise2((u-sp*1.0*t)*0.07*sc+13+seed, v*0.16*sc+7); fd = ss(c.dist, 22, 90); q = ss(n+(g-0.5)*1.1, *thr)*(1-fd)+fd*0.16*ss(g, 0.4, 0.8); al = ok*(1-np.exp(-0.42*a0*q*H/th))*ss(c.dist, near, near*4)*(1-ss(c.dist, far*0.4, far))*ss(dz, 0.002, 0.045)*ground(c)*low(c); al = np.minimum(al, 0.42)[..., None].astype(np.float32); L_ = getattr(c, "lit", None); c.C *= 1-al; c.C += dustlit(c, d)*al*(1.0 if L_ is None else L_[..., None])      # 单张大图：车影里的沙也照不到太阳
def crestline(c, thr=0.75*12000.0, win=0.30, soft=5):
    """沙脊线：每一列从画面底往上找第一处天空（飞在天上的东西不算），车挡住的地方用两边补上"""
    sky = (c.dist >= thr) | (c.S > 0.5); top = np.where(sky[::-1].any(0), c.H-sky[::-1].argmax(0), 0).astype(np.float32); n = int(win*c.W); X_ = np.arange(c.W); Dt = c.dist[np.clip(top.astype(int)+3, 0, c.H-1), X_]; car = np.zeros(c.W, bool)
    for k in [k for k in c.m if k.startswith("rig") and isinstance(c.m[k], dict) and "hull" in c.m[k]]:      # 车的轮廓不是沙脊：这几列用两边的沙脊接上
        M = np.array(c.m[k]["hull"]); q = np.array([hpt(M, x, y, z) for x in (-2.2, 2.2) for y in (-7.5, 7.5) for z in (0, 4.5)]); p, d = c.px(q); ok = np.isfinite(p[:, 0]); r = np.linalg.norm(M[:3, 3]-c.ro)
        if ok.any() and r < thr*0.3: x0, x1 = (np.nanmin(p[ok, 0]), np.nanmax(p[ok, 0])) if ok.all() else (0, c.W); car |= (X_ >= x0-8) & (X_ <= x1+8) & (Dt < r+9)
    if car.any() and (~car & (Dt < thr)).sum() > 0.08*c.W: g_ = np.flatnonzero(~car & (Dt < thr)); top = np.where(car, np.interp(X_, g_, top[g_]), top).astype(np.float32)
    y = grey_closing(np.pad(top, n, mode="edge"), size=n)[n:-n]; y = cv2.GaussianBlur(y[None].astype(np.float32), (0, 0), soft*c.k+0.5)[0]; D = c.dist[np.clip(y.astype(int)+3, 0, c.H-1), np.arange(c.W)]; ok = (np.abs(top-y) < 6*c.k) & (D < thr) & ~car
    if not ok.any(): return y, np.full(c.W, thr)
    from scipy.ndimage import median_filter as mf; g_ = np.flatnonzero(ok); return y, cv2.GaussianBlur(np.interp(X_, g_, mf(D[g_], min(len(g_), int(0.05*c.W)) | 1, mode="nearest"))[None].astype(np.float32), (0, 0), 0.035*c.W)[0]      # 沙脊边上的距离有毛刺：不抹平的话天上会出竖条
def spindrift(c, a0=0.6, Hm=0.8, V=6.0, slope=0.10, seed=0, line=None, sc=1.0):
    """沙脊上被风吹起来的沙尘；V 是沿画面水平方向的风速（米/秒，向右为正）"""
    y0, D = crestline(c) if line is None else line; P, d = world(c); s = 2*c.ty/c.H*D; h = (y0[None]-(np.arange(c.H)+0.5)[:, None])*s[None]; x = (c.X*c.tx)*D[None]+c.ro@c.right; h = h.astype(np.float32); x = x.astype(np.float32); X = x-V*c.t; q = np.maximum(h, 0)
    n = 0.5*noise2(X*0.42*sc+seed-np.sign(V)*q*0.9, q*2.4*sc+seed)+0.32*noise2((X-V*0.35*c.t)*1.2*sc+50-np.sign(V)*q*2.0, q*5.5*sc+31)+0.18*noise2((X-V*0.6*c.t)*3.2*sc+17, q*12*sc+77); g = noise2((x-V*0.7*c.t)*0.10*sc+seed+5, np.full_like(x, seed*3.3+0.5+0.3*c.t)); a = a0*np.exp(-np.maximum(h, 0)/(Hm*(0.5+1.3*g)))*ss(n+(g-0.5)*0.9, 0.36, 0.80)*ss(h, -0.25*Hm, 0.06*Hm); a = (a*(c.dist > D[None]*0.6)).astype(np.float32)[..., None]; c.C *= 1-a; T, I = c.haze_at(float(np.median(D)), c.W/2, c.H/2); c.C += (dustlit(c, d)*T+I)*a
def motes(c, n=90, R=2.6, size=0.0022, inten=0.8, seed=0, wind=(0.9, 0.35, 0.05)):
    """镜头前的浮尘，逆光时发亮"""
    r = np.random.RandomState(seed); p = r.rand(n, 3)*2*R; w = np.array(wind)
    def P(t): q = (p+w*t+0.05*np.sin(p[:, ::-1]*7+t*3)-c.ro) % (2*R)-R+c.ro; return q
    b = P(c.t); a = b-w*0.5/FPS; v = b-c.ro; z = v@c.fwd; ok = z > 0.45; dv = v/np.linalg.norm(v, axis=1, keepdims=True); l = 0.25+0.8*ph(dv@c.sun, 0.75); col = np.array([1, 0.86, 0.66])*l[:, None]*float(c.sun_rgb.mean()); W0 = size*0.55*(0.4+r.rand(n)**2*1.6)
    k = inten*1.5*ss(z, 0.45, 1.3)/(1+0.14*np.linalg.norm(a-b, axis=1)/W0); h = (a+b)/2      # 拖得越长越淡、贴着镜头的淡掉、两头渐隐：不然像画面上的划痕
    c.lines(a[ok], h[ok], col[ok], W0[ok], k[ok], fade=(0.0, 1.0), minw=0.6); c.lines(h[ok], b[ok], col[ok], W0[ok], k[ok], fade=(1.0, 0.0), minw=0.6)
def ring(c, C, pos, R, amp, w=0.12):
    """冲击波：一圈折射"""
    p, d = c.px([pos])
    if not np.isfinite(p[0, 0]): return C
    q = R/d[0]/c.tx*0.5*c.W; x = (c.X*0.5+0.5)*c.W-p[0, 0]; y = (0.5-c.Y*0.5)*c.H-p[0, 1]; r = np.sqrt(x*x+y*y)+1e-3; k = (np.exp(-((r-q)/(w*q+2))**2)*amp*c.k*(c.dist > d[0]*0.8)).astype(np.float32); yy, xx = np.mgrid[0:c.H, 0:c.W].astype(np.float32); return cv2.remap(C, xx+(x/r*k).astype(np.float32), yy+(y/r*k).astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
def flare(c, C, k=1.0, col=(1, 0.78, 0.5)):
    """太阳在画面里时的镜头光斑（很淡）"""
    p, _ = c.px([c.ro+c.sunv*1000])
    if not np.isfinite(p[0, 0]): return C
    x, y = p[0]; X = (c.X*0.5+0.5)*c.W; Y = (0.5-c.Y*0.5)*c.H; r = 9*c.k; vis = float(((c.dist > 0.875*MF)*np.exp(-((X-x)**2+(Y-y)**2)/(2*(r*2)**2))).sum()/(2*math.pi*(r*2)**2)); vis = min(1.0, vis) if 0 <= x < c.W and 0 <= y < c.H else 0.25*math.exp(-max(0, abs(x-c.W/2)-c.W/2, abs(y-c.H/2)-c.H/2)/(200*c.k))
    o = np.zeros_like(C); cx, cy = c.W/2, c.H/2
    for f, R, a, tint in ((-0.35, 30, 0.020, (1, 0.72, 0.45)), (-0.62, 18, 0.030, (1, 0.6, 0.4)), (-1.15, 70, 0.010, (0.95, 0.85, 0.8))):
        q = np.sqrt((X-(cx+(x-cx)*f))**2+(Y-(cy+(y-cy)*f))**2)/(R*c.k); o += (ss(q, 1.05, 0.85)*(0.55+0.45*np.minimum(q, 1)**2)*a)[..., None].astype(np.float32)*np.array(tint, np.float32)
    g = np.sqrt((X-x)**2+(Y-y)**2)/(420*c.k); o += (np.exp(-g*2.6)*0.06)[..., None].astype(np.float32)*np.array(col, np.float32); return C+o*k*vis
def burner(c, M, on=1.0, xs=(-0.62, 0.62), y0=-9.6, z=1.55, L=7.5):
    """加力尾焰：蓝芯 + 橙色外焰 + 马赫环"""
    if on <= 0: return
    M = np.asarray(M)
    def W(p): return (M@np.array([*p, 1.0]))[:3]
    f = 0.92+0.08*wob(c.t, 3, 13)
    for x in xs:
        n = 22; u = np.linspace(0, 1, n+1); P = np.array([W((x, y0-L*q*f, z)) for q in u])
        for w, a, col in ((0.95, 0.9, (3.0, 1.15, 0.34)), (0.52, 2.2, (6.5, 3.0, 1.1)), (0.24, 4.0, (9, 7, 6.5))): q = u[:-1]; I = a*np.exp(-q*(2.2 if w > 0.6 else 3.6))*(1+0.75*np.cos(q*L*4.4+0.4)**6*(w < 0.6)); c.lines(P[:-1], P[1:], np.array(col), w*(1-0.55*q), I*on*0.42)
        glowball(c, W((x, y0-0.1, z)), 0.55, (1, 0.72, 0.45), 26*on)
def flames(c, pos, t0, k=1.0, yaw=0.0, phase=0, sig=1.0, shadow=0.5, fade=0.5, soft=0):
    """燃烧残骸：贴着车体的火 + 黑烟柱"""
    dt = c.t-t0
    if dt < 0: return
    v = sim("wreck").at(phase+dt*24, loop=40, soft=soft); a = float(ss(dt, 0, fade)); v = dict(v, d=v["d"]*a, f=v["f"]*a); c.vol(v, pos, euler(yaw), 0.55*sig, SOOT, None, fire=5.5*k, shadow=shadow, glow=0.7)

# ================= 各镜头 =================
# 每个镜头：CFG 里是天空 / 雾 / 曝光 / 调色；fx_<镜头>(c, geo) 往画面里加东西；post_<镜头>(c, C) 在光晕之后、调色之前
def cfg(sky=DAY, sun_e=5.2, sun_c=(1.0, 0.86, 0.68), k=1.0, beta=0.0007, hs=45.0, amb=0.80, warm=(0.0, 0.0, 0.0), scat=0.5, g=0.6, ex=1.32, gain=(1, 1, 1), sat=1.26, power=1.26, off=0.0, bloom=0.075, streak=0.008, vig=0.30, grain=0.0055, split=0.5, ca=0.0005, z0=None): return dict(locals())
CFG = {
    "s01": cfg(DAWN, 1.6, (1, 0.55, 0.28), beta=0.00022, hs=30.0, amb=0.6, scat=0.7, g=0.72, ex=0.42, sat=1.22, power=1.48, bloom=0.08, vig=0.42, gain=(1.02, 0.98, 1.04)),
    "s02a": cfg(RISE, 4.6, (1, 0.66, 0.38), k=0.9, beta=0.0009, hs=30, ex=1.0, sat=1.20, power=1.20),
    "s02b": cfg(RISE, 4.6, (1, 0.66, 0.38), k=0.9, beta=0.0009, hs=30, ex=1.0, sat=1.20, power=1.20),
    "s02c": cfg(RISE, 4.6, (1, 0.66, 0.38), k=0.9, beta=0.0009, hs=30, ex=1.0, sat=1.20, power=1.20),
    "s03": cfg(RISE, 5.4, (1, 0.60, 0.32), k=0.85, beta=0.0016, hs=12.0, amb=0.62, scat=0.35, g=0.70, ex=0.78, sat=1.26, power=1.30, bloom=0.085, vig=0.34),
    "s04": cfg(beta=0.00045, hs=60, ex=1.30, sat=1.05, power=1.30, vig=0.0, bloom=0.05, streak=0.0, grain=0.009, split=0.0, ca=0.0012),
    "s05a": cfg(), "s05b": cfg(beta=0.0014), "s06a": cfg(), "s06b": cfg(ex=0.95, bloom=0.09), "s06c": cfg(ex=1.15, vig=0.38, bloom=0.09), "s06d": cfg(beta=0.0016), "s07": cfg(beta=0.0010, hs=26, ex=1.22, power=1.34),
    "s08": cfg(ex=1.2), "s07b": cfg(beta=0.0011, hs=26, ex=1.24, power=1.34), "s08b": cfg(beta=0.0008, hs=30, ex=1.22, power=1.32), "s09": cfg(ex=1.1), "s10a": cfg(sun_e=5.6, beta=0.00011, hs=1500.0, amb=1.0, scat=0.5, ex=1.10, sat=1.10), "s10b": cfg(ex=1.36, power=1.32, streak=0.005), "s10c": cfg(beta=0.0010, hs=26, ex=1.22, power=1.34), "s11": cfg(ex=1.2),
    "s12": cfg(DUSK, 2.4, (1, 0.5, 0.22), beta=0.00016, hs=40.0, amb=0.5, scat=0.8, g=0.74, ex=0.205, sat=1.24, power=1.36, bloom=0.09, vig=0.42),
    "s13": cfg(DUSK, 3.0, (1, 0.5, 0.22), k=0.55, beta=0.0010, hs=16.0, amb=0.55, scat=0.9, g=0.74, ex=0.235, sat=1.22, power=1.32, bloom=0.10, vig=0.42),
}
def hzc(h, m): h = np.array(h, float); return h*np.minimum(1, m/h.max(1, keepdims=True))      # 压亮度不变色相
def skygrade(c, lo, hi, e0=0.0, e1=8.0, k=0.6, comp=0.0):
    """天空调色：按仰角在两种色调之间过渡（保留云的明暗），k 是混合强度，comp 压缩亮度"""
    world(c); el = np.degrees(np.arcsin(np.clip(c.dirs[..., 2], -1, 1))); u = ss(el, e0, e1)[..., None]; m = np.clip(c.S*2.2, 0, 1)[..., None]; r = 1/(1+(c.C@np.array([0.3, 0.55, 0.15], np.float32))[..., None]*comp); q = c.C*r; L = (q@np.array([0.3, 0.55, 0.15], np.float32))[..., None]; t = np.array(lo)*(1-u)+np.array(hi)*u; q = q*(1-k)+L*t.astype(np.float32)*k; c.C = (c.C*(1-m)+q*m).astype(np.float32)
def hpt(M, *p): return (np.array(M)@np.array([*p, 1.0]))[:3]

def fx_s01(c, geo):
    skygrade(c, (1.45, 0.80, 0.42), (0.80, 0.78, 1.05), 0.5, 5.0, 0.35); sundisc(c, 90, 0.27, (1, 0.72, 0.40), 1.0, 3.0, (1, 0.56, 0.28))
    for k in range(3): M = np.array(c.m[f"rig{k}"]["hull"]); idle(c, M, k)
    c.after.append(lambda: spindrift(c, 0.62, 0.75, 5.5, seed=1, line=crestline(c, win=0.24)))
def idle(c, M, k, dens=0.10):
    """怠速排烟：用发动机排烟模拟的后半段循环"""
    f = -M[:3, 1]; c.vol(sim("exhaust").at(28+(c.t*24+k*9) % 60 if False else 24+(c.t*24+k*11) % 34), hpt(M, -1.25, -3.6, -0.33), dirR([f[0], f[1], 0]), dens*8.0, (0.16, 0.15, 0.145), shadow=0.0)
def fx_s02a(c, geo):
    motes(c, 120, 2.2, seed=1); M = np.array(c.m["rig0"]["hull"]); u = c.m["rig0"]["u"]-60.0; R = np.random.RandomState(4)
    if c.t > 0.20:     # 履带一动，板子上的沙往下掉
        for i in range(26):
            t0 = 0.22+0.045*i
            if t0 > c.t: break
            p0 = hpt(M, 1.37+R.uniform(-0.28, 0.28), 3.55+R.uniform(-0.1, 0.12), R.uniform(0.25, 0.95)); chunks(c, t0, p0, 16, 0.1, 0.9, 0.7, seed=i, col=(0.15, 0.108, 0.066), w=0.0035, up=-0.3, floor=M[2, 3]-0.02); n = 7; a = c.t-t0-np.arange(n)*0.018; q = np.maximum(a, 0)      # 沙是一缕一缕流下来的：细粒子很淡，外面裹一层软的
            puffs(c, p0+np.stack([R.randn(n)*0.035+0.10*q, R.randn(n)*0.03, -0.35*q-3.1*q*q], 1), np.where(a > 0, a, -1), 0.018, 0.10, (0.30, 0.215, 0.125), 0.34, 0.62, seed=i*3)
    if u > 0.02: p = np.array([hpt(M, 1.37+R.uniform(-0.4, 0.4), 3.2+R.uniform(-1.2, 0.6), 0.12) for _ in range(26)]); t0 = 0.25+R.rand(26)*1.2; q = np.maximum(c.t-t0, 0); puffs(c, p+np.array([0.35, 0.1, 0.22])*q[:, None], np.where(c.t > t0, q, -1), 0.10, 0.55, SAND, 0.20, 1.6, seed=3)
    c.after.append(lambda: blow(c, a0=0.35, H=0.10, near=0.6, far=60, sc=1.4))
def fx_s02b(c, geo): motes(c, 150, 2.4, seed=2, size=0.002); c.after.append(lambda: blow(c, a0=0.4, H=0.3, near=6, far=200))
def fx_s02c(c, geo):
    M = np.array(c.m["rig0"]["hull"]); f = -M[:3, 1]; c.vol(sim("exhaust").at(max(0, c.t*24)), hpt(M, -1.25, -3.62, -0.33), dirR([f[0], f[1], 0]), 3.4, (0.15, 0.14, 0.135), shadow=0.6, light=1.0); u = c.m["rig0"]["u"]-58.0; motes(c, 80, 2.6, seed=3)
    if u > 0.05: trail(c, geo, 0, dens=0.55*float(ss(u, 0.05, 1.4)), phase=40, clip_u=-3.9-u*1.2-1.5, fr=40+c.t*24)
    if c.t > 0.3:      # 左边履带和排气口往外翻的尘：盖过车尾那条棱，不然尘土像被车角一刀切开
        R = np.random.RandomState(6); n = 60; t0 = 0.32+np.arange(n)/n*1.2; a = c.t-t0; q = np.maximum(a, 0); k = np.arange(n) % 2 == 0; p = np.where(k[:, None], hpt(M, -1.72, -3.25, 0.22), hpt(M, -1.45, -3.75, 0.95)); back = np.array([f[0], f[1], 0]); left = -M[:3, 0]; v = back*R.uniform(0.3, 1.5, n)[:, None]+left*R.uniform(0.15, 1.5, n)[:, None]+np.array([0, 0, 1.0])*R.uniform(0.15, 0.75, n)[:, None]
        puffs(c, p+R.randn(n, 3)*0.14+v*(1-np.exp(-1.6*q))[:, None]/1.6, np.where(a > 0, a, -1), 0.16, 1.05, SAND, 0.20, 1.7, seed=40)
    c.after.append(lambda: blow(c, a0=0.4, H=0.14, near=1.0, far=120, sc=1.2))
def post_s02c(c, C):
    M = np.array(c.m["rig0"]["hull"]); p, d = c.px([hpt(M, -0.9, -2.6, 2.3)]); X = (c.X*0.5+0.5)*c.W; Y = (0.5-c.Y*0.5)*c.H; r = 1.5/d[0]/c.tx*0.5*c.W; return shimmer(c, C, (np.exp(-((X-p[0, 0])/r)**2-(np.maximum(Y-p[0, 1], -(Y-p[0, 1])*0.45)/r)**2)).astype(np.float32), 3.0, 1.0, 1.3)
def fx_s03(c, geo):
    sundisc(c, 200, 0.42, (1, 0.80, 0.52))
    for k in range(3): trail(c, geo, k, dens=[0.72, 0.80, 0.95][k], phase=k*37+10, shadow=0.55)
    c.after.append(lambda: (blow(c, a0=0.45, H=0.35, near=6, far=420, sc=0.8), spindrift(c, 0.55, 1.6, 7, seed=4, line=crestline(c, win=0.06))))
def zoom04(c): return c.m["lens"]/430.0
def fx_s04(c, geo):
    t = c.t; z = zoom04(c); G = np.array(c.m["glint"]); q = sum(a*math.exp(-((t-b)/w)**2) for a, b, w in ((0.55, 0.62, 0.05), (0.8, 1.34, 0.07), (1.0, 1.78, 0.09), (0.7, 2.06, 0.05), (0.9, 2.62, 0.07), (0.6, 3.05, 0.06)))      # 观瞄镜反光，一闪一闪
    if q > 0.02: c.after.append(lambda: starglint(c, G, q))
    if t > 3.77: M = np.array(c.m["muz"]); g = c.ro-M; g = g/np.linalg.norm(g); gunfire(c, 3.80, M, g, 2.4, seed=9, tr=False); glowball(c, M+g*1.0, 2.6, (1, 0.72, 0.42), 60*math.exp(-((t-3.83)/0.07)**2))
def starglint(c, P, q, col=(1.0, 0.93, 0.78)):
    """镜片反光：小亮点 + 很细的十字星芒"""
    p, d = c.px([P])
    if not np.isfinite(p[0, 0]): return
    X = (c.X*0.5+0.5)*c.W-p[0, 0]; Y = (0.5-c.Y*0.5)*c.H-p[0, 1]; k = c.k; r = np.sqrt(X*X+Y*Y)/k; ax = np.abs(X)/k; ay = np.abs(Y)/k; o = 26*np.exp(-(r/2.6)**2)+1.6*np.exp(-r/9)+4.5*np.exp(-ay/0.9)*np.exp(-ax/26)+3.0*np.exp(-ax/0.9)*np.exp(-ay/15); c.C += (o*q)[..., None].astype(np.float32)*np.array(col, np.float32)
def post_s04(c, C):
    z = zoom04(c); C = shimmer(c, C, ss(c.dist, 90, 330).astype(np.float32)*(0.45+0.55*(c.dist < 0.875*MF)), 1.0+0.85*z, 0.75, 0.8); f = 7.0*math.exp(-((c.t-2.41)/0.055)**2)+3.0*float(ss(c.t, 2.44, 2.50))*(1-float(ss(c.t, 2.50, 2.72)))+2.2*(1-float(ss(c.t, 0.0, 0.30)))      # 换倍率时短暂虚焦
    return cv2.GaussianBlur(C, (0, 0), f*c.k) if f*c.k > 0.35 else C
_font = {}
def font(n, sz):
    from PIL import ImageFont
    if (n, sz) not in _font: _font[(n, sz)] = ImageFont.truetype(f"{F}/assets/font/{n}.ttf" if not n.startswith("/") else n, sz)
    return _font[(n, sz)]
JB = "/usr/share/fonts/truetype/jetbrains-mono/JetBrainsMono-Medium.ttf"
class Pen:
    """2 倍超采样的单色线条 / 文字层，最后缩回来得到抗锯齿的覆盖率"""
    def __init__(s, W, H):
        from PIL import Image, ImageDraw
        s.W, s.H = W, H; s.im = Image.new("L", (W*2, H*2), 0); s.d = ImageDraw.Draw(s.im)
    def line(s, x0, y0, x1, y1, w=1.5, a=1.0): s.d.line([x0*2, y0*2, x1*2, y1*2], fill=int(255*a), width=max(1, int(round(w*2))))
    def text(s, x, y, t, f, sz, a=1.0, anchor="ls"): s.d.text((x*2, y*2), t, font=font(f, int(sz*2)), fill=int(255*a), anchor=anchor)
    def arc(s, x, y, r, a0, a1, w=1.5, a=1.0): s.d.arc([(x-r)*2, (y-r)*2, (x+r)*2, (y+r)*2], a0, a1, fill=int(255*a), width=max(1, int(round(w*2))))
    def dot(s, x, y, r, a=1.0): s.d.ellipse([(x-r)*2, (y-r)*2, (x+r)*2, (y+r)*2], fill=int(255*a))
    def get(s): return cv2.resize(np.asarray(s.im, np.float32)/255, (s.W, s.H), interpolation=cv2.INTER_AREA)
def ui_s04(c, y):
    """炮长镜：圆形视场、密位分划、测距、弹种、方位"""
    W, H = c.W, c.H; k = c.k; t = c.t; cx, cy = W/2, H/2; z = zoom04(c); mil = 0.001/c.tx*0.5*W; R = 596*k; P = Pen(W, H); D = Pen(W, H); rs = np.random.RandomState(int(t*24)); lz = 2.78      # lz：激光测距时刻
    L = P.line; g = 20*k; L(cx-g-34*k, cy, cx-g, cy, 1.6*k); L(cx+g, cy, cx+g+34*k, cy, 1.6*k); L(cx, cy+g, cx, cy+g+26*k, 1.6*k); P.dot(cx, cy, 1.7*k)      # 中心分划
    for sg in (-1, 1): L(cx, cy, cx+sg*9*k, cy+8*k, 0.1, 0.0)
    X1 = 400*k; sm = 1 if z < 1.6 else 0.5; n = 1       # 横向密位刻度
    L(cx-X1, cy, cx-g-52*k, cy, 1.1*k, 0.75); L(cx+g+52*k, cy, cx+X1, cy, 1.1*k, 0.75)
    while n*sm*mil < X1:
        x = n*sm*mil; big = abs(n*sm % 5) < 1e-6 if z < 1.6 else n % 2 == 0; h = (11 if big else 6)*k
        if x > g+52*k: [L(cx+s_*x, cy-h, cx+s_*x, cy+h*0.2, 1.1*k, 0.85) for s_ in (-1, 1)]
        if big and x > g+52*k: [P.text(cx+s_*x, cy+24*k, f"{n*sm:g}", JB, 13*k, 0.7, "ms") for s_ in (-1, 1)]
        n += 1
    for i in range(1, 7): h = i*0.8*mil if z < 1.6 else i*0.32*mil; w = (13 if i % 2 == 0 else 7)*k; (L(cx-w, cy+g+26*k+h, cx+w, cy+g+26*k+h, 1.1*k, 0.75) if g+26*k+h < 250*k else None)      # 下方距离分划
    px_, d = c.px([np.array(c.m["tgt"])]); q = float(ss(t, 2.58, 2.80))       # 目标框：四角收拢
    if t > 2.58 and np.isfinite(px_[0, 0]):
        bx, by = px_[0]; r = 1.95/d[0]/c.tx*0.5*W; bw = (r+34*k)*(2.1-1.1*q); bh = (r*0.50+30*k)*(2.1-1.1*q); e = 22*k; al = q*(1 if t > 2.95 or int(t*24) % 2 else 0.45)
        for sx in (-1, 1):
            for sy in (-1, 1): L(bx+sx*bw, by+sy*bh, bx+sx*(bw-e), by+sy*bh, 2.0*k, al); L(bx+sx*bw, by+sy*bh, bx+sx*bw, by+sy*(bh-e), 2.0*k, al)
        if t > lz: P.text(bx+bw+10*k, by-bh+14*k, "目标", "sans500", 19*k, 0.95)
    # 视场外两侧的字
    a = c.m["ang"]; f = np.array(c.fwd); brg = (330.0+a[0]*1.0+0.02*wob(t, 3, 2)) % 360; el = math.degrees(math.asin(f[2])); xl = 118*k; xr = W-118*k; cn = "sans500"
    def row(x, yy, lab, val, anchor, a_=1.0, u=""): D.text(x, yy, lab, cn, 17*k, 0.62*a_, anchor); D.text(x, yy+34*k, val, JB, 29*k, a_, anchor)
    row(xl, 214*k, "方位", f"{brg:05.1f}°", "ls"); row(xl, 306*k, "俯仰", f"{el:+05.2f}°", "ls"); row(xl, 398*k, "倍率", f"×{4 if z < 1.6 else 12}", "ls"); D.text(xl, 512*k, "昼光", cn, 21*k, 0.9); D.text(xl, 546*k, "稳定", cn, 21*k, 0.9 if t < 2.95 or t > 3.35 or int(t*24) % 4 < 2 else 0.25)
    rng = "----" if t < lz else (f"{rs.randint(300, 900):04d}" if t < lz+0.17 else f"{int(round(c.m['range'][0])):04d}"); row(xr, 214*k, "测距  米", rng, "rs", 1.0 if t > lz else 0.55); row(xr, 306*k, "弹种", "", "rs"); D.text(xr, 340*k, "穿甲弹", cn, 27*k, 1.0, "rs"); row(xr, 398*k, "待发", "", "rs"); D.text(xr, 432*k, "就绪", cn, 27*k, 1.0, "rs")
    if lz-0.02 < t < lz+0.22: D.text(xr, 512*k, "激光", cn, 21*k, 1.0, "rs"); P.arc(cx, cy, 46*k, 0, 360, 1.6*k, 0.9)
    # 方位条
    yb = H-54*k; bw = 210*k; D.line(cx-bw, yb, cx+bw, yb, 1.0*k, 0.0)
    # 视场圆：硬边 + 边缘压暗 + 一圈很细的冷暖色边
    X = (c.X*0.5+0.5)*W-cx; Y = (0.5-c.Y*0.5)*H-cy; r = np.sqrt(X*X+Y*Y); m = 1-ss(r, R-5*k, R+3*k); v = 1-0.62*ss(r, R*0.62, R)**1.5; y = y*(m*v)[..., None]
    e = np.exp(-((r-R+6*k)/(3.2*k))**2)[..., None]; y = y+e*np.array([0.03, 0.06, 0.09])*0.9+np.exp(-((r-R+11*k)/(3.0*k))**2)[..., None]*np.array([0.055, 0.03, 0.008])*0.9
    y = y+(1-m)[..., None]*np.array([0.010, 0.013, 0.013])
    # 屏幕纹理 + 发光线条
    j = 1+0.012*wob(t, 9, 6); A = P.get()*m; B = D.get(); o = np.clip(A+B, 0, 1); hl = cv2.GaussianBlur(o, (0, 0), 5*k)*0.55+cv2.GaussianBlur(o, (0, 0), 1.4*k)*0.35; col = np.array([0.74, 1.0, 0.66], np.float32); sh = cv2.GaussianBlur(A, (0, 0), 2.2*k)*0.55
    y = y*(1-np.clip(sh, 0, 0.6))[..., None]; y = y*(1-o*0.88)[..., None]+(o*0.94*j)[..., None]*col+hl[..., None]*col*np.array([0.5, 1.0, 0.55])*0.42; ln = 1-0.035*(np.arange(H) % 3 == 0)[:, None, None]; return np.clip(y*ln, 0, 1)
def fx_s05a(c, geo):
    H = 0.55; hit = np.array(c.m["hit"]); trail(c, geo, 0, 0.75, 20, wid=12); trail(c, geo, 1, 0.75, 70, wid=12); boom(c, H, hit, 11.0, 0.8, 3, n=80, floor=hit[2]-0.4); tracer(c, hit+np.array([-150.0, 330.0, 24.0]), hit, 1+(c.t-H)*1500/362, L=34)
    R = np.random.RandomState(6)       # 炸断的履带板
    if c.t > H:
        q = c.t-H
        for i in range(7): v = np.array([R.uniform(-5, 1), R.uniform(-3, 5), R.uniform(5, 10)]); p = hit+v*q-np.array([0, 0, 4.9*q*q]); a = q*R.uniform(8, 20)+i; e = np.array([math.cos(a), 0.3, math.sin(a)])*0.24; (c.lines([p-e], [p+e], (0.045, 0.04, 0.035), 0.09, 0.98, mode=1) if p[2] > hit[2]-0.3 else None)
    c.after.append(lambda: blow(c, a0=0.4, near=2.5))
def fx_s05b(c, geo):
    M = np.array(c.m["turret"]); f = M[:3, 1].copy(); f[2] = 0; TB = 0.86; R = np.random.RandomState(8); H2 = np.array(c.m["rig0"]["hull"]); g = np.array(c.m["rig0"]["hull"])[:3, 3]; q0 = np.array(c.m["rig0"]["hull"])
    if c.t > TB-0.02: c.vol(sim("screen").at((c.t-TB)*24), (T0_5b[0], T0_5b[1], T0_5b[2]), ldir(f), 0.55, (0.86, 0.86, 0.85), None, shadow=0.8, g=0.35)
    for i in range(12):       # 12 枚烟幕弹：发射闪光 + 抛射尾烟
        side = -1 if i < 6 else 1; t0 = 0.40+0.022*(i % 6)+0.01*(side > 0); p0 = hpt(M, side*1.62, 0.35+0.13*(i % 3), 0.35+0.16*(i % 2)); a = math.atan2(f[1], f[0])+math.radians([-46, 46][side > 0]*(0.15+0.17*(i % 6))); d = np.array([math.cos(a), math.sin(a), 0]); te = TB+0.035*(i % 6)-t0
        if c.t < t0: continue
        dt = c.t-t0; (glowball(c, p0+d*0.3, 0.16, (1, 0.75, 0.45), 60*math.exp(-(dt/0.04)**2)) if dt < 0.12 else None); n = 46; s = np.linspace(0.02, 1, n)*min(dt/te, 1); P = p0+d*(27*s)[:, None]+np.array([0, 0, 1.0])*((9.6*s-6.0*s*s))[:, None]; age = dt-s*te; puffs(c, P, age, 0.07, 0.34, (0.78, 0.77, 0.75), 0.15, 1.1, seed=i*5)
        if dt < te: c.lines([P[-2]], [P[-1]], (0.05, 0.05, 0.05), 0.09, 0.95, mode=1)
    puffs(c, np.array([hpt(M, sd*1.75, 0.55, 0.45)+np.array([0, 0, 0.3])*max(c.t-0.42, 0) for sd in (-1, 1)]), np.array([c.t-0.42]*2), 0.35, 1.1, (0.80, 0.79, 0.76), 0.6, 1.6, seed=90)
    trail(c, geo, 0, 0.55*float(ss(c.t, 0.2, 1.0)), 15, wid=9, back=20); hit = np.array(c.m["rig1"]["hull"]); lingering(c, hpt(hit, -1.6, 3.9, 0.3), 0.8+c.t, 6.5)
    for t0, y in ((0.02, 0.0), (1.30, 1.0)): p1 = g+np.array([-9.0+13*y, -14.0, 0.2]); tracer(c, g+np.array([-120, 420, 30.0]), p1, (c.t-t0)*1500/450, L=34); boom(c, t0+0.29, p1, 5.0, 1.1*y, 11+int(y), n=40)
    c.after.append(lambda: blow(c, a0=0.4, near=4))
T0_5b = [0, 0, 0]
def lingering(c, pos, age, size, dens=0.5):
    """爆炸过后还没散的沙尘（GE 爆炸后半段，慢放）"""
    c.explosion(48+age*16, pos, size, 0.8, sig=0.55*dens*2, alb=(0.44, 0.36, 0.27), fire=0.0, shadow=0.6)
def fx_s06a(c, geo):
    motes(c, 150, 2.2, seed=6); M = np.array(c.m["rig0"]["hull"]); P = M[:3, 3]
    c.vol(sim("screen").at(72+c.t*22), P+np.array([1.0, -34.0, 0]), euler(math.radians(82)), 0.10, (0.80, 0.80, 0.79), None, shadow=0.35, g=0.45); c.after.append(lambda: blow(c, a0=0.4, near=2))
def fx_s06b(c, geo):
    sundisc(c, 220, 0.42, (1, 0.88, 0.68)); m = np.array(c.m["muzzle"]); g = np.array(c.m["gundir"]); m0 = np.array(MUZ["s06b"]); gunfire(c, 0.92, m0, g, 1.5, seed=2); chunks(c, 0.95, m0+g*2.2-np.array([0, 0, 1.9]), 130, 2, 11, 1.4, 5, col=(0.30, 0.22, 0.14), w=0.014, up=0.9, spread=1.0)
    c.after.append(lambda: (blow(c, a0=0.45, H=0.22, near=1.2, far=200, sc=1.1), spindrift(c, 0.4, 1.2, 6, seed=2, line=crestline(c, win=0.10))))
def fx_s06c(c, geo):
    m = np.array(c.m["muzzle"]); g = np.array(c.m["gundir"]); t = c.t; pr = np.array(c.m["proj"]); fr = 5+t*15.0; c.vol(sim("muzzle_slow").at(min(fr, 89)), m-np.array([0, 0, 2.15]), ldir(g), 0.75, (0.52, 0.50, 0.47), SAND2, fire=0.9*math.exp(-t/2.4), shadow=0.5, glow=2.0*math.exp(-t/0.9), step=0.8, colors=GUNFIRE); glowball(c, m+g*0.5, 0.5, (1, 0.72, 0.4), 30*math.exp(-t/0.35)); R = np.random.RandomState(5); n = 170; d = R.randn(n, 3)*0.30+g; d /= np.linalg.norm(d, axis=1, keepdims=True); v = R.uniform(0.7, 4.6, n); s = v*(t+0.18); P = m+d*s[:, None]; c.lines(P-d*(v*0.030)[:, None], P, np.array([10, 4.6, 1.5])*(0.4+R.rand(n))[:, None], 0.0035, (0.8*np.exp(-t*R.uniform(0.3, 1.5, n))))
    motes(c, 70, 1.4, 0.0012, seed=4, wind=(0.05, 0.02, 0)); r_ = 0.55+t*0.10; c.shock = (pr+g*0.25, r_)
def post_s06c(c, C):
    # 弹体前方的马赫波：很淡的一圈折射
    g = np.array(c.m["gundir"]); pr = np.array(c.m["proj"]); p, d = c.px([pr+g*0.42, pr-g*0.6]); a, b = p; ax = (b-a)/max(np.linalg.norm(b-a), 1e-3); X = (c.X*0.5+0.5)*c.W-a[0]; Y = (0.5-c.Y*0.5)*c.H-a[1]; u = X*ax[0]+Y*ax[1]; v = -X*ax[1]+Y*ax[0]; w = np.abs(v)-u*0.30; k = (np.exp(-(w/(5*c.k+u*0.012))**2)*(u > 0)*np.exp(-np.maximum(u, 0)/(620*c.k))*3.2*c.k).astype(np.float32); yy, xx = np.mgrid[0:c.H, 0:c.W].astype(np.float32); sg = np.sign(v).astype(np.float32); return cv2.remap(C, xx-ax[1].astype(np.float32)*sg*k, yy+ax[0].astype(np.float32)*sg*k, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
def fx_s06d(c, geo):
    H, A = 0.30, 0.52; side = np.array(c.m["hit"]); rg = np.array(c.m["ring"]); hull = np.array(c.m["hull"]); base = np.array([rg[0], rg[1], hull[2, 3]]); trail(c, geo, 0, 0.30, 5, wid=9); fromp = side+np.array([30.0, -95.0, -2.0]); tracer(c, fromp, side, 1+(c.t-H)*1650/100, L=26); sparks(c, H, side, 420, 4, 75, 0.42, side-hull[:3, 3]+np.array([0, -2.5, 1.0]), 0.9, 4, w=0.0042, inten=1.7); sparks(c, H, side, 60, 10, 90, 0.5, side-hull[:3, 3]+np.array([0, -2.5, 1.0]), 0.7, 14, w=0.008, inten=1.5)
    if c.t > H: q = c.t-H; glowball(c, side, 0.55, (1, 0.85, 0.6), 130*math.exp(-(q/0.05)**2)); puffs(c, np.array([side+np.array([0.3, -0.5, 0.5])*q*1.5]), np.array([q]), 0.5, 1.4, (0.5, 0.47, 0.43), 0.7, 1.4, seed=2)
    if c.t > A-0.02:
        q = max(c.t-A, 0); f = hull[:3, 1]; c.vol(sim("cookoff").at(q*24), base, ldir(f), 0.55, (0.13, 0.115, 0.10), None, fire=3.2, shadow=0.7, glow=1.4); glowball(c, rg+np.array([0, 0, 0.8]), 2.2, (1, 0.62, 0.28), 55*math.exp(-(q/0.09)**2)); sparks(c, A, rg, 520, 10, 48, 1.3, (0.05, 0, 1), 0.42, 9, w=0.011, drag=0.7, inten=1.6); sparks(c, A+0.10, rg, 420, 6, 30, 1.5, (0.1, 0, 1), 0.8, 10, w=0.008, drag=0.6, inten=1.5); chunks(c, A, rg, 40, 6, 24, 1.6, 11, col=(0.03, 0.028, 0.026), w=0.09, up=1.3)
        T = np.array(c.m["tur"]); P = T[:3, 3]; n = 14; qs = np.linspace(0, q, n); puffs(c, np.array([rg+np.array([1.6, 1.0, 11.5])*s-np.array([0, 0, 4.9*s*s]) for s in qs]), q-qs+0.02, 0.9, 1.1, (0.11, 0.10, 0.095), 0.55, 1.6, seed=30)
    c.after.append(lambda: (blow(c, a0=0.4, near=6), spindrift(c, 0.45, 0.9, 6, seed=2, line=crestline(c, win=0.20))))
def post_heat(c, C, near=60, far=240, amp=1.1): return shimmer(c, C, ss(c.dist, near, far).astype(np.float32)*(0.35+0.65*(c.dist < 0.875*MF)), amp, 1.0, 1.0)
def fx_s07(c, geo):
    P = [np.array(q) for q in c.m["muz"]]; F = {2: 2.55, 4: 2.95, 0: 3.20, 6: 3.42, 1: 3.62, 5: 3.80}
    for k in range(8): trail(c, geo, k, 0.42, k*17, wid=9, back=30, h=0.30, shadow=0.45, step=1.1)
    for k, t0 in F.items():
        if c.t < t0-0.03: continue
        M = np.array(c.m["hulls"][k]); g = np.array([-30.0, -100.0, P[k][2]-3])-P[k]+np.array([(k-3)*9.0, 0, 0]); g = g/np.linalg.norm(g); gunfire(c, t0, P[k], g, 1.8, seed=k, sig=0.9, tr=True, dust=0.6, zf=1.1)
    c.after.append(lambda: (blow(c, a0=0.4, near=20, far=300), spindrift(c, 0.45, 0.8, 6, seed=2, line=crestline(c, win=0.10))))
def post_s07(c, C): return post_heat(c, C, 60, 200, 1.5)
def fx_s08(c, geo):
    motes(c, 130, 2.4, seed=8); I = [np.array(q) for q in c.m["imp"]]; boom(c, 0.60, I[0], 13.0, 0.5, 5, n=90); boom(c, 1.55, I[1], 9.0, 2.1, 6, n=60); M2 = np.array(c.m["rig1"]["hull"]); p = hpt(M2, -1.6, 3.9, 0.3); lingering(c, p, 2.2+c.t, 7.0, 0.35); R = np.random.RandomState(6)
    # 车尾慢慢飘的黑烟
    n = 34; a = (np.arange(n)/n*2.6+c.t) % 2.6; b = hpt(M2, -0.6, -3.0, 1.7); puffs(c, b+np.stack([a*2.4+0.25*np.sin(np.arange(n)*2.1), a*0.9+0.2*np.cos(np.arange(n)*1.7), a*1.7], 1), a+0.05, 0.22, 1.5, (0.10, 0.095, 0.09), 0.34, 2.7, seed=12)
    if c.t > 1.0:          # 落下来的沙粒
        q = R.rand(700, 3)*np.array([7, 7, 5.0])+c.ro+c.fwd*4-np.array([3.5, 3.5, 2.5]); f = np.clip((c.t-0.95)/0.2, 0, 1)*np.clip((2.3-c.t)/0.9, 0, 1); z = (q[:, 2]-(c.t*(4+3*R.rand(700)))) % 5+c.ro[2]-2.0; q[:, 2] = z; q = q[np.linalg.norm(q-c.ro, axis=1) > 1.9]; d_ = np.array([0.006, 0, 0.030]); [c.lines(q+d_*(i+1), q+d_*i, (0.40, 0.30, 0.19), 0.0013, 0.24*f, fade=((0, 1), (1, 0))[1-i], mode=1, minw=0.4) for i in (0, 1) if f > 0]
    c.after.append(lambda: blow(c, a0=0.4, near=2))
def fx_s07b(c, geo):
    P = [np.array(q) for q in c.m["muz"]]; F = {2: 0.62, 3: 1.52, 1: 2.30}
    for k in range(8): trail(c, geo, k, 0.62, k*23, wid=9, back=30, h=0.27, shadow=0.5, step=1.0)
    for k, t0 in F.items():
        if c.t < t0-0.03: continue
        g = c.ro+np.array([[-6.0, 0, 7.0], [9.0, 0, 9.0], [-11.0, 0, 5.0]][{2: 0, 3: 1, 1: 2}[k]])-P[k]; g = g/np.linalg.norm(g); gunfire(c, t0, P[k], g, 1.8, seed=k+30, sig=0.75, tr=True, dust=0.55, zf=1.1)
    boom(c, 1.16, np.array(c.m["imp"]), 5.5, 0.9, 41, n=60); c.after.append(lambda: (blow(c, a0=0.45, near=4, far=300), spindrift(c, 0.45, 0.8, 6, seed=6, line=crestline(c, win=0.12))))
def post_s07b(c, C): return post_heat(c, C, 25, 100, 1.7)
def even(c, P, rx, ry, k=0.92, sig=110):
    """沙坡上一块不自然的暗斑：按周围的明暗找平（只动大块明暗，沙纹和颗粒留着；车和车影子不碰）。P 世界坐标中心，rx、ry 米"""
    W_, _ = world(c); m = np.exp(-(((W_[..., 0]-P[0])/rx)**2+((W_[..., 1]-P[1])/ry)**2)**1.6)*(c.dist < 2000)*(c.S < 0.05)
    for q in [q for q in c.m if q.startswith("rig")]: h = np.array(c.m[q]["hull"])[:3, 3]; m = m*ss(np.linalg.norm(W_-h, axis=-1), 6.5, 11.0)
    m = m.astype(np.float32)
    if m.max() < 0.02: return
    L = (c.C@np.array([.2126, .7152, .0722], np.float32)).astype(np.float32); f = c.k; w = ((m < 0.12)*(np.abs(c.dist-np.linalg.norm(np.array(P)-c.ro)) < 45)*(L > 1e-4)).astype(np.float32); B = lambda x, s_: cv2.GaussianBlur(x, (0, 0), s_*f); big = B(L*w, sig)/np.maximum(B(w, sig), 1e-3); loc = np.maximum(B(L, 4), 1e-4); c.C *= (1+m*k*(np.clip(big/loc, 0.6, 2.6)-1))[..., None]
def fx_s08b(c, geo):
    even(c, (9.4, 58.0, 11.0), 8.5, 15.0)
    motes(c, 90, 2.4, seed=18)
    for k in range(8): trail(c, geo, k, 0.55, k*19, wid=8, back=26, h=0.34, shadow=0.45, step=1.1)
    M2 = np.array(c.m["hull2"]); lingering(c, hpt(M2, -1.6, 3.9, 0.3), 4.2+0.5*c.t, 7.0, 0.22); p = np.array(c.m["hull"])[:3, 3]+np.array([-3.0, 17.0, 0.0]); lingering(c, p, 0.7+c.t, 6.0, 0.45)
    n = 40; a = (np.arange(n)/n*3.2+c.t) % 3.2; b = hpt(M2, -0.6, -3.0, 1.7); puffs(c, b+np.stack([a*2.2+0.28*np.sin(np.arange(n)*2.1), a*0.9+0.22*np.cos(np.arange(n)*1.7), a*1.9], 1), a+0.05, 0.22, 1.7, (0.10, 0.095, 0.09), 0.30, 3.3, seed=12)
    c.after.append(lambda: (blow(c, a0=0.5, near=3, far=300), spindrift(c, 0.4, 1.0, 6, seed=8, line=crestline(c, win=0.12))))
def post_s08b(c, C): return post_heat(c, C, 90, 220, 0.9)
def fx_s09(c, geo):
    J = np.array(c.m["jet"]); TP = 2.28; on = float(ss(c.t, TP-0.6, TP+0.1)); c.flying(hpt(J, 0, -1.0, 1.5), 13.5); burner(c, J, on); P = J[:3, 3]; D = np.linalg.norm(P-c.ro); M2 = np.array(c.m["rig1"]["hull"]); lingering(c, hpt(M2, -1.6, 3.9, 0.3), 5.0, 7.0, 0.22); motes(c, 70, 2.4, 0.0013, 0.35, seed=9)
    # 翼尖涡 + 机翼上的凝结云
    v = J[:3, 1]
    for sx in (-6.35, 6.35): n = 40; s = np.linspace(0, 1, n); a = np.array([hpt(J, sx*(1-0.02*q*10), -6.8-q*46, 2.35) for q in s]); c.after.append(lambda a=a, s=s: ribbon(c, a, 0.07+0.42*s, 0.50*np.minimum(s*14, 1)*(1-s)**1.6*on, np.array([1, 1, 1.02])*float(c.sun_rgb.mean()*0.9+c.sky_rgb.mean()), 1.2))
    R = np.random.RandomState(2); n = 46; x = R.uniform(-4.6, 4.6, n); y = -3.2-np.abs(x)*0.55-R.rand(n)*2.6; p = np.array([hpt(J, a, b, 2.9+R.uniform(-0.15, 0.4)) for a, b in zip(x, y)]); (puffs(c, p, np.full(n, 0.12)+0.05*R.rand(n), 0.9, 2.2, (0.95, 0.95, 0.97), 0.085*on, 1.2, seed=int(c.t*24)*3) if on > 0.05 and D > 12 else None)
    if c.t > TP-0.05:           # 尾流把沙吹起来：一路追着飞机
        q = c.t-TP; R = np.random.RandomState(7); n = 90; yy = c.ro[1]-40+R.rand(n)*260; t0 = (yy-c.ro[1]+3)/215.0+0.16; xx = c.ro[0]+6.5+R.randn(n)*4.0; a = q-t0; zz = np.full(n, c.ro[2]-0.6); puffs(c, np.stack([xx+np.sign(R.randn(n))*a*3.5, yy+a*9, zz+np.maximum(a, 0)*1.3], 1), a, 0.8, 3.6, SAND, 0.34, 1.9, seed=70)
    c.after.append(lambda: blow(c, a0=0.4+1.6*float(ss(c.t, TP+0.1, TP+0.5)), near=1.8, wind=WIND*(1+1.5*float(ss(c.t, TP, TP+0.4)))))
def post_s09(c, C):
    J = np.array(c.m["jet"]); on = float(ss(c.t, 1.68, 2.38))
    if on <= 0: return C
    P = np.array([hpt(J, 0, -10-3.0*i, 1.55) for i in range(8)]); p, d = c.px(P); m = np.zeros((c.H, c.W), np.float32); X = (c.X*0.5+0.5)*c.W; Y = (0.5-c.Y*0.5)*c.H
    for i in range(8):
        if np.isfinite(p[i, 0]): r = (1.3+0.28*i)/d[i]/c.tx*0.5*c.W; m = np.maximum(m, (np.exp(-((X-p[i, 0])**2+(Y-p[i, 1])**2)/(r*r))*(1-i/9)).astype(np.float32))
    return shimmer(c, C, m*on, 4.0, 1.3, 2.0)
def cloudshadow(c, k=0.45, sc=0.00055, seed=0):
    """云影：在地面世界坐标里铺一层大块明暗"""
    P, d = world(c); n = 0.65*noise2(P[..., 0]*sc+3+seed, P[..., 1]*sc+c.t*0.01)+0.35*noise2(P[..., 0]*sc*2.7+40, P[..., 1]*sc*2.7+9); m = 1-k*(1-ss(n, 0.42, 0.62))*(c.dist < 3900)*ss(c.dist, 60, 200); c.C *= m[..., None].astype(np.float32)
def fx_s10a(c, geo):
    cloudshadow(c); J = np.array(c.m["jet"]); R = np.random.RandomState(2); on = 0.8
    for sx in (-6.35, 6.35): n = 36; s = np.linspace(0, 1, n); a = np.array([hpt(J, sx, -6.8-q*24, 2.35) for q in s]); c.after.append(lambda a=a, s=s: ribbon(c, a, 0.04+0.26*s, 0.42*np.minimum(s*12, 1)*(1-s)**1.5*on, np.array([1, 1, 1.02])*float(c.sun_rgb.mean()*0.9+c.sky_rgb.mean()), 1.0))
    n = 60; w = 230.0*c.t; p = np.stack([R.uniform(-60, 60, n), (R.rand(n)*500-w*1.0) % 500-250+J[1, 3], R.uniform(-45, 35, n)], 1); p[:, 0] += J[0, 3]; p[:, 2] += J[2, 3]; ok = np.linalg.norm(p-c.ro, axis=1) > 14
def post_s10a(c, C):
    J = np.array(c.m["jet"]); m = np.zeros((c.H, c.W), np.float32); X = (c.X*0.5+0.5)*c.W; Y = (0.5-c.Y*0.5)*c.H
    for x in (-0.62, 0.62):
        P = np.array([hpt(J, x, -10.2-1.1*i, 1.6) for i in range(9)]); p, d = c.px(P)
        for i in range(9):
            if np.isfinite(p[i, 0]): r = (0.62+0.10*i)/d[i]/c.tx*0.5*c.W; m = np.maximum(m, (np.exp(-((X-p[i, 0])**2+(Y-p[i, 1])**2)/(r*r))*(1-i/10)).astype(np.float32))
    return shimmer(c, C, m, 5.0, 1.6, 3.0)
def faded(q, k=0.22):
    """模拟范围的四边渐隐（每边 k 成宽）：不然扬沙到了范围边上会齐刷刷断成一道竖线"""
    d = q["d"]; w = lambda n: ss(np.minimum(np.arange(n)+0.5, n-np.arange(n)-0.5)/n, 0.0, k).astype(np.float32); return dict(q, d=d*w(d.shape[2])[None, None]*w(d.shape[1])[None, :, None])
def fx_s10b(c, geo):
    H = [np.array(c.m["h0"]), np.array(c.m["h1"])]; R = np.random.RandomState(4); hz = c.m["gz"]
    # 旋翼下洗：从沙脊后面翻上来的尘
    if os.path.exists(F+"/sim/downwash/info.npz"):
        for i, M in enumerate(H): P = M[:3, 3]; c.vol(faded(sim("downwash").at(20+c.t*24)), (P[0], P[1]+4.0, hz[i]), np.eye(3), (0.040 if i == 0 else 0.055)*float(1-0.4*ss(c.t, 1.0, 2.5)), SAND, None, shadow=0.3)
    for i, M in enumerate(H):       # 火箭弹：左右吊舱轮流打
        for j, t0 in enumerate(np.arange(1.5+0.06*i, 2.6, 0.12)):
            dt = c.t-t0
            if dt < 0: break
            sx = (-1 if j % 2 else 1)*2.15; p0 = hpt(M, sx, 1.6, 1.15); d = M[:3, 1]+np.array([0.004*(j % 3-1), 0, -0.030+0.004*(j % 4)]); d /= np.linalg.norm(d); s = lambda q: 45*q+0.5*420*q*q; n = 30; L = s(min(dt, 0.55)); u = np.linspace(0, 1, n)*L; tt = (-45+np.sqrt(45*45+2*420*u))/420; P = p0+d*u[:, None]; r = np.linalg.norm(P-c.ro, axis=1); ok = r > 3.0
            puffs(c, P[ok], (dt-tt)[ok]+0.02, 0.11, 0.55, (0.80, 0.79, 0.77), 0.40, 1.3, seed=i*40+j*3); h = p0+d*s(dt); (glowball(c, h, 0.10, (1, 0.74, 0.42), 26) if np.linalg.norm(h-c.ro) > 4 and dt < 0.6 else None); (c.lines([h-d*1.5], [h], (9.0, 4.4, 1.6), 0.075, 2.2, fade=(0.0, 1.0)) if dt < 0.6 else None); (c.lines([h], [h+d*1.1], (0.06, 0.06, 0.055), 0.05, 0.9, mode=1) if dt < 0.6 else None); (glowball(c, p0, 0.20, (1, 0.7, 0.4), 22*math.exp(-(dt/0.05)**2)) if dt < 0.14 else None)
    c.after.append(lambda: (blow(c, a0=0.6, near=4), spindrift(c, 0.7, 1.4, 5, seed=2, line=crestline(c, win=0.10))))
def fx_s10c(c, geo):
    HL = [np.array(q) for q in c.m["hulls"]]; TH = c.m["th"]; S = [13, 11, 9.5, 14, 10.5, 12, 11.5, 15]; Y = [0.3, 1.9, 4.0, 2.6, 5.2, 0.9, 3.3, 1.4]
    for i, (p, th) in enumerate(zip(HL, TH)):
        if c.t < th-0.6: continue
        top = p+np.array([-26.0+4*(i % 3), -62.0, 150.0]); (tracer(c, top, p, 1+(c.t-th)*260/165, L=2.6, col=(0.05, 0.05, 0.05), w=0.16, inten=0.0) if False else None)
        if th-0.6 < c.t < th: q = (c.t-th)*250; d = (p-top)/np.linalg.norm(p-top); b = p+d*q; c.lines([b-d*2.4], [b+d*0.6], (0.05, 0.05, 0.052), 0.34, 0.85, mode=1)
        boom(c, th, p+np.array([0, 0, 0.3]), S[i]*1.35, Y[i], 20+i, alb=(0.36, 0.28, 0.20) if i % 2 else (0.20, 0.165, 0.13), n=70, up=1.0, base=0.08); flames(c, p+np.array([0, 0, 0.2]), th+0.55, 1.0, -math.pi/2+0.12*(i%3-1), i*23, 0.8, fade=1.0, soft=0.24)
    c.after.append(lambda: (blow(c, a0=0.4, near=20, far=320), spindrift(c, 0.45, 0.8, 6, seed=2, line=crestline(c, win=0.10))))
def post_s10c(c, C):
    for i, (p, th) in enumerate(zip(c.m["hulls"], c.m["th"])):
        q = c.t-th
        if 0 < q < 0.30: C = ring(c, C, np.array(p)+np.array([0, 0, 1.5]), 3+q*340*0.35, 5.5*(1-q/0.30), 0.10)
    return post_heat(c, C, 60, 200, 1.1)
def fx_s11(c, geo):
    F0 = 1.62; M = np.array(c.m["rig0"]["hull"]); trail(c, geo, 0, 1.0, 12, wid=11, speed=1.25); trail(c, geo, 1, 0.9, 55, wid=11, speed=1.25); A = SMK_11
    c.vol(sim("screen").at(88+c.t*20), A, euler(math.radians(84)), 0.42*float(1-0.3*ss(c.t, 0.5, 2.5)), (0.80, 0.79, 0.77), None, shadow=0.55, g=0.4); g = np.array(c.m["gundir"]); m = np.array(c.m["muzzle"]); m0 = np.array(MUZ["s11"][0]); g0 = np.array(MUZ["s11"][1]); gunfire(c, F0, m0, g0, 1.5, seed=5, sig=0.42*float(1-0.55*ss(c.t, F0+0.3, F0+1.2)), dust=0.40, zf=1.3); boom(c, 0.55, M0_11+np.array([-13.0, -6.0, 0.0]), 8.0, 1.2, 31, n=60); boom(c, 2.05, M0_11+np.array([11.0, -2.0, 0.3]), 6.5, 2.4, 33, n=60); motes(c, 90, 2.4, seed=11); c.after.append(lambda: blow(c, a0=0.5, H=0.18, near=1.2))
M0_11 = np.zeros(3); SMK_11 = np.zeros(3); MUZ = {}
def fx_s12(c, geo):
    skygrade(c, (1.75, 0.76, 0.18), (1.02, 0.66, 0.62), 0.3, 6.0, 0.80, 0.25); sundisc(c, 90, 0.26, (1, 0.70, 0.36), 3.2, 3.4, (1, 0.50, 0.17))
    for k in range(3): trail(c, geo, k, 0.30, k*31, wid=9, back=38, shadow=0.0, light=5.0)
    for i, (x, y, s) in enumerate(((-150, 640, 1.9), (95, 900, 2.6), (210, 760, 1.6))): v = sim("wreck").at(c.t*24*0.55+i*50, loop=40); v = dict(v, lo=v["lo"]*s, h=v["h"]*s); c.vol(v, (x, y, c.ro[2]-9), euler(0.15*i), 0.16/s, (0.05, 0.045, 0.045), None, fire=0.6, shadow=0.0)
    c.after.append(lambda: (blow(c, a0=0.5, near=3), spindrift(c, 0.6, 0.8, 5, seed=3, line=crestline(c, win=0.24))))
def fx_s13(c, geo):
    skygrade(c, (1.72, 0.78, 0.22), (0.95, 0.70, 0.84), 0.3, 11.0, 0.72, 0.16); sundisc(c, 260, 0.36, (1, 0.64, 0.28), 2.6, 5.0, (1, 0.50, 0.17)); motes(c, 110, 2.6, seed=13, size=0.002, wind=(1.4, 0.2, 0.03)); c.after.append(lambda: blow(c, a0=0.30, H=0.10, near=1.5, far=34, sc=0.8, wind=np.array([4.6, 0.9, 0])))
def spaced(P, x, y, t, f, sz, sp, a):
    """按字距排一行居中文字"""
    fo = font(f, int(sz*2)); w = [fo.getlength(ch)/2 for ch in t]; L = sum(w)+sp*(len(t)-1); q = x-L/2
    for ch, k in zip(t, w): P.text(q, y, ch, f, sz, a, "ls"); q += k+sp
def ui_s13(c, y):
    W, H = c.W, c.H; k = c.k; t = c.t; a = float(ss(t, 1.35, 2.15)); P = Pen(W, H)
    if a > 0: spaced(P, W/2, H*0.735, "没有人，单独作战。", "serif600", 40*k, (15+5*float(ss(t, 1.3, 4.5)))*k, a)
    b = float(ss(t, 2.1, 2.9))
    if b > 0: spaced(P, W/2, H*0.90, "ROBLOX", "sans900", 21*k, 13*k, 0.82*b)
    o = P.get(); g = cv2.GaussianBlur(o, (0, 0), 9*k); y = y*(1-0.35*np.clip(cv2.GaussianBlur(o, (0, 0), 14*k)*2.2, 0, 1))[..., None]; y = y*(1-o)[..., None]+o[..., None]*np.array([1.0, 0.955, 0.89])+g[..., None]*np.array([1.0, 0.62, 0.30])*0.22; return np.clip(y, 0, 1)*float(ss(t, -0.05, 0.40))*(1-float(ss(t, 4.02, 4.46)))
FL = ("s01", "s06b", "s12", "s13"); RAYS = {"s01": 0.07, "s03": 0.10, "s06b": 0.06, "s12": 0.07, "s13": 0.26}

def compose(shot, C, D, S, m, geo, fnum=0):
    q = CFG[shot]; H, W = D.shape; c = Ctx(C.copy(), D, m, q["sky"], q["sun_e"], q["sun_c"], m["t"], W, H); c.S = S; K = c.K; z0 = q["z0"] if q["z0"] is not None else (GZ.get(shot, c.ro[2]-3)); c.hz_args = (q["beta"], q["hs"], z0, hzc(K["hz"], 2.4), c.th0, c.sunv, c.sun_rgb*q["scat"], q["g"], q["amb"]*q["k"], np.array(q["warm"], float)); c.after = []
    f = globals().get("fx_"+shot)
    late = []; orig = (c.lines,)      # 发光 / 遮挡线条要画在烟雾之后：先记下来
    def lines(*a, **k): late.append((a, k))
    c.lines = lines
    gl = []; G = globals(); old_g, old_p = G["glowball"], G["puffs"]; G["glowball"] = lambda c_, *a, **k: gl.append((a, k)); pf = []; G["puffs"] = lambda c_, *a, **k: pf.append((a, k))
    try: (f(c, geo) if f else None)
    finally: G["glowball"], G["puffs"] = old_g, old_p; c.lines = orig[0]
    T_ = [time.time()]
    def haze2(C_, D_):       # 物体和天空各过各的雾，再按天空占比混合，边缘不会出亮边
        B = C_.copy(); a = (c.ro, c.right, c.up, c.fwd, c.tx, c.ty, *c.hz_args); _haze(C_, D_, *a); _haze(B, np.full_like(D_, MF), *a); C_ += (B-C_)*c.S[..., None]
    c.run_vols(haze2); T_.append(time.time()); [old_p(c, *a, **k) for a, k in pf]; T_.append(time.time()); [g() for g in c.after]; T_.append(time.time()); [old_g(c, *a, **k) for a, k in gl]; [c.lines(*a, **k) for a, k in late]; T_.append(time.time()); PROF.update({k: round(b-a, 1) for k, a, b in zip(("vol", "puff", "after", "line"), T_, T_[1:])})
    C = c.C; P = globals().get("post_"+shot); C = P(c, C) if P else C
    if shot in RAYS: C = rays(c, C, RAYS[shot])
    C = bloom(C, c.k, q["bloom"], q["streak"]); C = flare(c, C, 1.0) if shot in FL else C
    y = finish(c, C, q["ex"], q["gain"], q["sat"], q["power"], q["off"], q["split"], q["vig"], q["grain"], q["ca"], seed=fnum); U = globals().get("ui_"+shot); return U(c, y) if U else y
PROF = {}; FAR = {"s10a": None, "s10c": 1400.0}
GZ = {}
def prepare(shot, meta, geo):
    """需要整段信息的量（炮口位置、起始位置……）"""
    k0 = sorted(meta, key=int); m0 = meta[k0[0]]
    if geo.z is not None and "z0" in geo.z: GZ[shot] = float(np.median(geo.z["z0"]))-1.0
    if shot == "s06b": a = meta.get("21", m0); MUZ[shot] = a["muzzle"]
    if shot == "s11": a = meta[min(meta, key=lambda i: abs(int(i)-39))]; MUZ[shot] = (a["muzzle"], a["gundir"]); M = np.array(m0["rig0"]["hull"]); globals()["M0_11"] = np.array(meta[min(meta, key=lambda i: abs(int(i)-45))]["rig0"]["hull"])[:3, 3]; globals()["SMK_11"] = M[:3, 3]+np.array([-4.0, -13.0, -0.6])
    if shot == "s05b": M = np.array(m0["rig0"]["hull"]); T0_5b[:] = list(M[:3, 3])
def main():
    import argparse; ap = argparse.ArgumentParser(); ap.add_argument("shot"); ap.add_argument("--src"); ap.add_argument("--meta"); ap.add_argument("--out"); ap.add_argument("--frames"); ap.add_argument("--th", type=int, default=4); ap.add_argument("--w", type=int, default=1920); ap.add_argument("--jpg", action="store_true"); a = ap.parse_args(); nb.set_num_threads(a.th); cv2.setNumThreads(a.th)
    src = a.src or f"{F}/render/{a.shot}"; md = a.meta or f"{F}/render/{a.shot}"; meta = json.load(open(md+"/meta.json")); geo = Geo(md); prepare(a.shot, meta, geo); out = a.out or f"{F}/comp/{a.shot}"; os.makedirs(out, exist_ok=True); fl = eval(a.frames) if a.frames else [int(k) for k in sorted(meta, key=int)]
    for i in fl:
        p = f"{src}/{i:04d}.exr"; o = f"{out}/{i:04d}."+("jpg" if a.jpg else "png")
        if not os.path.exists(p): continue
        if not a.jpg and os.path.exists(o) and os.path.getmtime(o) > os.path.getmtime(p): continue
        t0 = time.time(); C, D, S = load(p, FAR.get(a.shot, 900.0))
        if a.w != D.shape[1]: s = a.w/D.shape[1]; C = cv2.resize(C, (a.w, round(D.shape[0]*s)), interpolation=cv2.INTER_AREA); D = cv2.resize(D, (C.shape[1], C.shape[0]), interpolation=cv2.INTER_NEAREST); S = cv2.resize(S, (C.shape[1], C.shape[0]), interpolation=cv2.INTER_AREA)
        y = compose(a.shot, C, D, S, meta[str(i)], geo, i); cv2.imwrite(o+".tmp."+o[-3:], (y[..., ::-1]*255+0.5).astype(np.uint8), [cv2.IMWRITE_JPEG_QUALITY, 92] if a.jpg else [cv2.IMWRITE_PNG_COMPRESSION, 3]); os.replace(o+".tmp."+o[-3:], o); print("COMP", a.shot, i, round(time.time()-t0, 1), "s", PROF, flush=True)
if __name__ == "__main__": main()
