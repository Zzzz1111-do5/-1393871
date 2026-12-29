"""体积渲染（numba）：爆炸 / 烟柱 / 尘雾。单次散射 + 多次散射近似 + 自发光，无噪点，1080p 级几秒一帧。
体素数据来自 JangaFX 的 CC0 GroundExplosion（tools/film/README.md 里写了来源）。"""
import numpy as np, numba as nb, os

@nb.njit(cache=True, fastmath=True, inline="always")
def _tri(g, x, y, z):
    nz, ny, nx = g.shape
    if x < 0 or y < 0 or z < 0 or x >= nx-1 or y >= ny-1 or z >= nz-1: return 0.0
    i = int(x); j = int(y); k = int(z); fx = x-i; fy = y-j; fz = z-k
    a = g[k,j,i]*(1-fx)+g[k,j,i+1]*fx; b = g[k,j+1,i]*(1-fx)+g[k,j+1,i+1]*fx
    c = g[k+1,j,i]*(1-fx)+g[k+1,j,i+1]*fx; d = g[k+1,j+1,i]*(1-fx)+g[k+1,j+1,i+1]*fx
    return (a*(1-fy)+b*fy)*(1-fz)+(c*(1-fy)+d*fy)*fz

@nb.njit(cache=True, fastmath=True, parallel=True)
def light_grid(d, lx, ly, lz, sig, half):
    """每个（降采样）体素到太阳的光学厚度"""
    nz, ny, nx = d.shape; mz, my, mx = nz//half, ny//half, nx//half
    out = np.zeros((mz, my, mx), np.float32)
    st = 1.6
    for k in nb.prange(mz):
        for j in range(my):
            for i in range(mx):
                x = (i+0.5)*half; y = (j+0.5)*half; z = (k+0.5)*half; t = 0.0
                for s in range(260):
                    x += lx*st; y += ly*st; z += lz*st
                    if x < 0 or y < 0 or z < 0 or x > nx or y > ny or z > nz: break
                    t += _tri(d, x, y, z)*st
                out[k,j,i] = t*sig
    return out

@nb.njit(cache=True, fastmath=True, parallel=True)
def sky_grid(d, sig, half):
    """天光遮蔽：往上半球 7 个方向各走一段"""
    nz, ny, nx = d.shape; mz, my, mx = nz//half, ny//half, nx//half
    out = np.zeros((mz, my, mx), np.float32)
    D = np.array([[0,0,1.0],[0.75,0,0.66],[-0.75,0,0.66],[0,0.75,0.66],[0,-0.75,0.66],[0.68,0.68,0.28],[-0.68,-0.68,0.28]])
    for k in nb.prange(mz):
        for j in range(my):
            for i in range(mx):
                a = 0.0
                for q in range(7):
                    x = (i+0.5)*half; y = (j+0.5)*half; z = (k+0.5)*half; t = 0.0; st = 3.0
                    for s in range(16):
                        x += D[q,0]*st; y += D[q,1]*st; z += D[q,2]*st; st *= 1.12
                        if x < 0 or y < 0 or z < 0 or x > nx or y > ny or z > nz: break
                        t += _tri(d, x, y, z)*st
                    a += np.exp(-t*sig*0.45)
                out[k,j,i] = a/7
    return out

@nb.njit(cache=True, fastmath=True, parallel=True)
def march(d, f, mx, lt, sk, half, ro, right, up, fwd, tanx, tany, W, H, x0, y0, x1, y1, depth, scale, org, R, sig, sun, sky, alb, alb2, fire_i, fire_ramp, g, step, glow, seed):
    """ro 等都是世界坐标（米）。体素坐标 = R^T (p-org)/scale。返回预乘 RGB + alpha（只在 x0..x1,y0..y1 内）"""
    nz, ny, nx = d.shape; w = x1-x0; h = y1-y0
    out = np.zeros((h, w, 4), np.float32)
    o = np.zeros(3)
    for a in range(3):
        o[a] = ((ro[0]-org[0])*R[0,a]+(ro[1]-org[1])*R[1,a]+(ro[2]-org[2])*R[2,a])/scale
    ih = 1.0/half; mix = mx.shape[0] > 1
    for py in nb.prange(h):
        for px in range(w):
            u = ((px+x0+0.5)/W*2-1)*tanx; v = (1-(py+y0+0.5)/H*2)*tany
            wx = fwd[0]+right[0]*u+up[0]*v; wy = fwd[1]+right[1]*u+up[1]*v; wz = fwd[2]+right[2]*u+up[2]*v
            l = 1/np.sqrt(wx*wx+wy*wy+wz*wz); wx*=l; wy*=l; wz*=l
            dx = wx*R[0,0]+wy*R[1,0]+wz*R[2,0]; dy = wx*R[0,1]+wy*R[1,1]+wz*R[2,1]; dz = wx*R[0,2]+wy*R[1,2]+wz*R[2,2]
            tn = 0.0; tf = 1e9
            for a in range(3):
                dd = dx if a==0 else (dy if a==1 else dz); n = nx if a==0 else (ny if a==1 else nz)
                if abs(dd) < 1e-9:
                    if o[a] < 0 or o[a] > n: tf = -1.0
                    continue
                q0 = (0-o[a])/dd; q1 = (n-o[a])/dd
                if q0 > q1: q0, q1 = q1, q0
                if q0 > tn: tn = q0
                if q1 < tf: tf = q1
            dl = depth[py+y0, px+x0]/scale   # 场景深度（沿光线的距离，米→体素）
            if dl < tf: tf = dl
            if tf <= tn: continue
            # 太阳相函数（双瓣 HG，在世界系里算）
            cs = wx*sun[0]+wy*sun[1]+wz*sun[2]
            ph = 0.65*(1-g*g)/((1+g*g-2*g*cs)**1.5)+0.35*(1-0.09)/((1+0.09+0.6*cs)**1.5)
            hsh = np.sin((px+x0)*12.9898+(py+y0)*78.233+seed*37.7)*43758.5453; hsh -= np.floor(hsh)
            t = tn+step*hsh; T = 1.0; r=0.0; gg=0.0; b=0.0; a0 = tn
            while a0 < tf and T > 0.004:      # 每一步只算实际走过的那一段：头一步和撞上车体的最后一步按长度折算（不然火贴着炮塔的地方是一片麻点）
                a1 = t+0.5*step
                if a1 > tf: a1 = tf
                ws = a1-a0; a0 = a1; tm = t if t < tf-0.05 else tf-0.05
                if tm < tn: tm = tn
                x = o[0]+dx*tm; y = o[1]+dy*tm; z = o[2]+dz*tm
                den = _tri(d, x, y, z)
                fl = _tri(f, x, y, z)
                if den > 0.002 or fl > 0.004:
                    s = den*sig*ws; tr = np.exp(-s)
                    tau = _tri(lt, x*ih-0.5, y*ih-0.5, z*ih-0.5); am = _tri(sk, x*ih-0.5, y*ih-0.5, z*ih-0.5)
                    # 多次散射近似：三个倍频（Wrenninge）
                    L1 = np.exp(-tau)*ph+0.42*np.exp(-tau*0.32)*(0.6+0.4*ph)+0.2*np.exp(-tau*0.09)
                    edge = 1-np.exp(-den*sig*9)      # 粉糖效应，让轮廓有层次
                    L1 *= 0.35+0.65*edge
                    q = T*(1-tr); mm = _tri(mx, x, y, z) if mix else 0.0
                    r += q*(alb[0]*(1-mm)+alb2[0]*mm)*(sun[3]*L1+sky[0]*am); gg += q*(alb[1]*(1-mm)+alb2[1]*mm)*(sun[4]*L1+sky[1]*am); b += q*(alb[2]*(1-mm)+alb2[2]*mm)*(sun[5]*L1+sky[2]*am)
                    if fl > 0.004 and fire_i > 0:
                        c = min(fl, 1.0)*(fire_ramp.shape[0]-1); ic = int(c); fc = c-ic
                        if ic >= fire_ramp.shape[0]-1: ic = fire_ramp.shape[0]-2; fc = 1.0
                        e = T*fire_i*ws
                        r += e*(fire_ramp[ic,0]*(1-fc)+fire_ramp[ic+1,0]*fc); gg += e*(fire_ramp[ic,1]*(1-fc)+fire_ramp[ic+1,1]*fc); b += e*(fire_ramp[ic,2]*(1-fc)+fire_ramp[ic+1,2]*fc)
                    if glow > 0:   # 内部火光照亮周围烟（用火焰模糊格子不划算，直接按遮蔽近似）
                        q2 = q*glow*(1-am); r += q2*1.0; gg += q2*0.36; b += q2*0.08
                    T *= tr
                    t += step
                else:
                    t += step*1.7; a0 = t-0.5*step
            out[py,px,0]=r; out[py,px,1]=gg; out[py,px,2]=b; out[py,px,3]=1-T
    return out

# 火焰颜色：暗红 → 橙 → 黄白，强度随温度幂次上升
def ramp(n=64):
    t = np.linspace(0, 1, n)[:,None]; keys = np.array([[0,0.0,0.0,0.0],[0.08,0.05,0.004,0.0],[0.25,0.55,0.075,0.006],[0.5,2.4,0.62,0.07],[0.75,6.5,2.6,0.5],[1,13,7.2,2.2]])
    return np.concatenate([np.interp(t, keys[:,0], keys[:,c]) for c in (1,2,3)], 1).astype(np.float64)

from collections import OrderedDict
_LRU = [OrderedDict(), OrderedDict()]; _use = [0, 0]; BUDGET = [5.0e8, 6.0e8]      # 模拟帧的缓存：小的（远处并过体素的，循环播放，转一圈以后就不用再读盘）和大的分开算，互相不挤；加起来最多占这么多内存
def _keep(key, load):
    for L in _LRU:
        if key in L: L.move_to_end(key); return L[key]
    v = load(); n = sum(a.nbytes for a in v); i = 0 if n < 1.2e7 else 1; L = _LRU[i]; L[key] = v; _use[i] += n
    while _use[i] > BUDGET[i] and len(L) > 2: _, o = L.popitem(last=False); _use[i] -= sum(a.nbytes for a in o)
    return v

@nb.njit(cache=True, fastmath=True, parallel=True)
def _pool(a, f):
    nz, ny, nx = a.shape; mz = (nz+f-1)//f; my = (ny+f-1)//f; mx = (nx+f-1)//f; o = np.zeros((mz, my, mx), np.float32); w = np.float32(1.0/(f*f*f))
    for k in nb.prange(mz):
        for kk in range(k*f, min(nz, k*f+f)):
            for j in range(my):
                for jj in range(j*f, min(ny, j*f+f)):
                    for i in range(mx):
                        s = 0.0
                        for ii in range(i*f, min(nx, i*f+f)): s += a[kk, jj, ii]
                        o[k, j, i] += s*w
    return o
def pool(a, f):
    """每 f×f×f 个体素并成一个（平均）"""
    return a if a is None or f == 1 else _pool(np.ascontiguousarray(a), f)
class Explosion:
    """按需读取一帧体素；t 是素材时间（30 帧/秒，可以是小数：相邻两帧混合）"""
    LO = np.array([-112., -120., -160.])
    def __init__(s, root): s.root = root; s.cache = {}
    def _load(s, i, pl=1):
        i = max(0, min(189, int(i)))
        def go(): z = np.load(os.path.join(s.root, f"{i:04d}.npz")); return pool(z["d"], pl).astype(np.float32)*np.float32(float(z["dm"])/255), pool(z["f"], pl).astype(np.float32)*np.float32(float(z["fm"])/255)
        return _keep((s.root, i, pl), go)
    def at(s, fr, pl=1):
        a = int(np.floor(fr)); k = fr-a; d0, f0 = s._load(a, pl)
        if k < 0.02: return d0, f0
        d1, f1 = s._load(a+1, pl); return d0*(1-k)+d1*k, f0*(1-k)+f1*k

class SimVol:
    """fluid.py 的模拟结果；at(帧) -> 字典：密度、火焰、沙尘占比"""
    def __init__(s, root, kd=1.0, ks=1.0, ky=1.0): z = np.load(root+"/info.npz"); s.lo = z["lo"]; s.h = float(z["h"]); s.root = root; s.n = len([f for f in os.listdir(root) if f[0].isdigit()]); s.cache = {}; s.k = (kd, ks, ky)
    def _load(s, i, pl=1):
        i = max(0, min(s.n-1, int(i)))
        def go(): z = np.load(f"{s.root}/{i:04d}.npz"); g = lambda c, k: pool((z[c].astype(np.float32)/255)**2*np.float32(float(z[c+"m"])*k), pl); return g("d", s.k[0]), g("y", s.k[2]), g("s", s.k[1])
        return _keep((s.root, i, s.k, pl), go)
    def win(s, sh, soft):
        """盒子边上慢慢淡出（soft = 占几成宽）：不然烟碰到模拟盒子的边，在天上切出一道直边"""
        k = (sh, soft)
        if k not in s.cache: e = lambda n, one: (lambda i: np.clip((n-0.5-i if one else np.minimum(i+0.5, n-0.5-i))/(n*soft), 0, 1))(np.arange(n)); f = lambda t: (t*t*(3-2*t)).astype(np.float32); s.cache[k] = f(e(sh[0], True))[:, None, None]*f(e(sh[1], False))[None, :, None]*f(e(sh[2], False))[None, None, :]
        return s.cache[k]
    def at(s, fr, loop=0, soft=0, pl=1):
        """loop>0：最后 loop 帧和开头交叉淡化，循环播放"""
        if loop:
            L = s.n-loop; fr = fr % L; a = int(fr)
            if fr < loop: k = fr/loop; p = s._mix(fr, pl); q = s._mix(fr+L, pl); d, y, m = [q[i]*(1-k)+p[i]*k for i in range(3)]
            else: d, y, m = s._mix(fr, pl)
        else: d, y, m = s._mix(fr, pl)
        if soft: w = s.win(d.shape, soft); d, y, m = d*w, y*w, m*w
        t = d+m; return {"d": t, "f": y, "m": m/np.maximum(t, 1e-5), "lo": s.lo, "h": s.h*pl}
    def _mix(s, fr, pl=1):
        a = int(np.floor(fr)); k = fr-a; p = s._load(a, pl)
        if k < 0.02: return p
        q = s._load(a+1, pl); return tuple(p[i]*(1-k)+q[i]*k for i in range(3))

def _expl(vox, size, f_div=7.3, soot=0.55, cool=1.0, base=0.75, pl=1):
    """GE 爆炸 → 米制体素。火焰本身也要挡光（不然天空会透进来发粉）；贴地那一圈平的火盘压掉；cool<1：火球已经变暗，只剩芯子还亮；base：贴地尘环留多少（在山脊上要压掉，不然像飘着一个盘子）"""
    f = np.minimum(vox[1]/f_div, 1.3); h = size/170.0*pl; z = (np.arange(f.shape[0])+0.5)*h/size; w = (0.12+0.88*np.clip((z-0.015)/0.10, 0, 1)**1.5).astype(np.float32)[:, None, None]; f = f*w; d = vox[0]*(base+(1-base)*np.clip((z-0.01)/0.09, 0, 1)).astype(np.float32)[:, None, None]+soot*np.sqrt(f)
    if cool < 1: f = np.maximum(f-(1-cool)*0.62, 0)*(0.35+0.65*cool)
    return {"d": d, "f": f, "m": None, "lo": Explosion.LO*np.array([1, 1, 0])*size/170.0, "h": h}

@nb.njit(cache=True, fastmath=True, parallel=True)
def _shadow(d, org, R, scale, sig, P, ok, L, out):
    """地面 / 车体像素朝太阳方向穿过烟尘的透过率"""
    H, W = ok.shape; nz, ny, nx = d.shape
    for y in nb.prange(H):
        for x in range(W):
            if not ok[y, x]: continue
            q = np.zeros(3)
            for a in range(3): q[a] = ((P[y, x, 0]-org[0])*R[0, a]+(P[y, x, 1]-org[1])*R[1, a]+(P[y, x, 2]-org[2])*R[2, a])/scale
            tn = 0.0; tf = 1e9
            for a in range(3):
                n = nx if a == 0 else (ny if a == 1 else nz)
                if abs(L[a]) < 1e-9:
                    if q[a] < 0 or q[a] > n: tf = -1.0
                    continue
                q0 = (0-q[a])/L[a]; q1 = (n-q[a])/L[a]
                if q0 > q1: q0, q1 = q1, q0
                tn = max(tn, q0); tf = min(tf, q1)
            if tf <= tn: continue
            t = tn+0.8; s = 0.0
            while t < tf: s += _tri(d, q[0]+L[0]*t, q[1]+L[1]*t, q[2]+L[2]*t); t += 1.6
            out[y, x] *= np.exp(-s*1.6*sig)

_R32 = np.random.RandomState(77).rand(32, 32, 32).astype(np.float32)
@nb.njit(cache=True, fastmath=True)
def _ns(rs, x, y, z):
    x = x % 32; y = y % 32; z = z % 32; i = int(x); j = int(y); k = int(z); fx = x-i; fy = y-j; fz = z-k; fx = fx*fx*(3-2*fx); fy = fy*fy*(3-2*fy); fz = fz*fz*(3-2*fz); i %= 32; j %= 32; k %= 32; i1 = (i+1) % 32; j1 = (j+1) % 32; k1 = (k+1) % 32
    return ((rs[k,j,i]*(1-fx)+rs[k,j,i1]*fx)*(1-fy)+(rs[k,j1,i]*(1-fx)+rs[k,j1,i1]*fx)*fy)*(1-fz)+((rs[k1,j,i]*(1-fx)+rs[k1,j,i1]*fx)*(1-fy)+(rs[k1,j1,i]*(1-fx)+rs[k1,j1,i1]*fx)*fy)*fz-0.5
@nb.njit(cache=True, fastmath=True, parallel=True)
def _detail(g, rs, k, amp, var, sd):
    nz, ny, nx = g.shape; o = np.zeros((nz*k, ny*k, nx*k), np.float32)
    for K in nb.prange(nz*k):
        for J in range(ny*k):
            for I in range(nx*k):
                x = (I+0.5)/k-0.5; y = (J+0.5)/k-0.5; z = (K+0.5)/k-0.5; a = int(min(max(x, 0), nx-1)); b = int(min(max(y, 0), ny-1)); c = int(min(max(z, 0), nz-1))
                if g[c, b, a] <= 0 and _tri(g, x, y, z) <= 0:      # 周围两格都空就不用算
                    if g[max(c-2, 0), b, a]+g[min(c+2, nz-1), b, a]+g[c, max(b-2, 0), a]+g[c, min(b+2, ny-1), a]+g[c, b, max(a-2, 0)]+g[c, b, min(a+2, nx-1)] <= 0: continue
                if amp > 0:
                    dx = dy = dz = 0.0; f = 0.21; h = amp*2.6
                    for q in range(4):
                        dx += h*_ns(rs, x*f+sd, y*f+3.1, z*f+7.7); dy += h*_ns(rs, x*f+13.3, y*f+sd, z*f+1.9); dz += h*_ns(rs, x*f+5.7, y*f+17.1, z*f+sd); f *= 2.03; h *= 0.56
                    u = _tri(g, x+dx, y+dy, z+dz)
                    if u > 0: u *= max(0.0, 1+var*(1.5*_ns(rs, x*0.55+sd, y*0.55+9, z*0.40+4)+1.1*_ns(rs, x*1.25+2, y*1.25+sd, z*0.9+8)))
                else: u = _tri(g, x, y, z)
                o[K, J, I] = u
    return o
def detail(g, k, amp, var, sd):
    """体素拆成 1/k，按四层噪声把采样点挪开：模拟格子以下的卷须和丝（amp：挪几格；var：浓淡起伏）"""
    return _detail(np.ascontiguousarray(g), _R32, k, amp, var, sd)
def trim(v):
    """只留有烟的那一块（模拟盒子大半是空的；一镜几十团烟同时排着队，不裁能占 7 GB）"""
    d = v["d"]; occ = np.argwhere(d[::4, ::4, ::4]+(v["f"][::4, ::4, ::4] if v["f"] is not None else 0) > 0.004)
    if len(occ) == 0: return None
    lo = np.maximum(occ.min(0)*4-8, 0); hi = np.minimum(occ.max(0)*4+12, d.shape); sl = tuple(slice(a, b) for a, b in zip(lo, hi)); g = lambda a: None if a is None else np.ascontiguousarray(a[sl]).astype(np.float32, copy=True)
    return dict(v, d=g(d), f=g(v["f"]), m=g(v.get("m")), lo=np.asarray(v["lo"], float)+lo[::-1]*v["h"])
def place(v, pos, yaw):
    """裁掉空白并算出世界原点"""
    d = v["d"]; occ = np.argwhere(d[::4, ::4, ::4]+(v["f"][::4, ::4, ::4] if v["f"] is not None else 0) > 0.004)
    if len(occ) == 0: return None
    lo = np.maximum(occ.min(0)*4-6, 0); hi = np.minimum(occ.max(0)*4+10, d.shape); sl = tuple(slice(a, b) for a, b in zip(lo, hi)); g = lambda a: None if a is None else np.ascontiguousarray(a[sl]).astype(np.float32); R = np.asarray(yaw, float) if np.ndim(yaw) == 2 else np.array([[np.cos(yaw), -np.sin(yaw), 0], [np.sin(yaw), np.cos(yaw), 0], [0, 0, 1.0]]); return dict(d=g(d), f=g(v["f"]), m=g(v["m"]), R=R, scale=float(v["h"]), org=np.asarray(pos, float)+R@(np.asarray(v["lo"], float)+lo[::-1]*v["h"]))

def center(v, pos, R):
    d = v["d"][::6, ::6, ::6]; w = d.sum()
    if w <= 0: return np.asarray(pos, float)
    k, j, i = [(np.arange(n)*6+3)*v["h"] for n in d.shape]; c = np.array([(d.sum((0, 1))*i).sum(), (d.sum((0, 2))*j).sum(), (d.sum((1, 2))*k).sum()])/w+np.asarray(v["lo"], float); return np.asarray(pos, float)+(np.asarray(R)@c)

def shadow(cam, depth, v, pos, yaw, sun_dir, sig, world):
    """返回 H×W 的太阳透过率（乘到画面的阳光部分）"""
    p = place(v, pos, yaw); out = np.ones(depth.shape, np.float32)
    if p is None: return out
    _shadow(p["d"], p["org"], p["R"], p["scale"], sig*p["scale"], world, depth < 10500, p["R"].T@np.asarray(sun_dir, float), out); return out

def render(cam, depth, v, pos, yaw, sun_dir, sun_rgb, sky_rgb, alb=(0.62, 0.50, 0.38), alb2=None, sig=0.55, fire=1.0, g=0.45, step=0.9, glow=0.0, seed=0, colors=None):
    """cam: dict(ro,right,up,fwd,tanx,tany)；depth: H×W 沿光线距离（米）；v: SimVol.at() 或 _expl()；sig 是每米的消光系数"""
    p = place(v, pos, yaw)
    if p is None: return None
    d = p["d"]; H, W = depth.shape; scale = p["scale"]; org = p["org"]; R = p["R"]; f = p["f"] if p["f"] is not None else np.zeros((2, 2, 2), np.float32); m = p["m"] if (p["m"] is not None and alb2 is not None) else np.zeros((1, 1, 1), np.float32); sg = sig*scale
    P = np.array([[x, y, z] for x in (0, d.shape[2]) for y in (0, d.shape[1]) for z in (0, d.shape[0])])*scale; P = org+P@R.T; q = P-cam["ro"]; zc = q@cam["fwd"]
    if (zc <= 0.1).all(): return None
    if (zc <= 0.5).any(): x0, y0, x1, y1 = 0, 0, W, H
    else:
        sx = (q@cam["right"])/zc/cam["tanx"]; sy = (q@cam["up"])/zc/cam["tany"]
        x0 = int(np.floor((sx.min()*0.5+0.5)*W)); x1 = int(np.ceil((sx.max()*0.5+0.5)*W)); y0 = int(np.floor((0.5-sy.max()*0.5)*H)); y1 = int(np.ceil((0.5-sy.min()*0.5)*H)); x0, y0, x1, y1 = max(0, x0), max(0, y0), min(W, x1), min(H, y1)
        if x1 <= x0 or y1 <= y0: return None
    L = R.T@np.asarray(sun_dir, float); half = 2; lt = light_grid(d, L[0], L[1], L[2], sg, half); sk = sky_grid(d, sg, half); sun = np.concatenate([np.asarray(sun_dir, float), np.asarray(sun_rgb, float)])
    out = march(d, f, m, lt, sk, half, np.asarray(cam["ro"], float), np.asarray(cam["right"], float), np.asarray(cam["up"], float), np.asarray(cam["fwd"], float), cam["tanx"], cam["tany"], W, H, x0, y0, x1, y1, depth.astype(np.float32), scale, org, R, sg, sun, np.asarray(sky_rgb, float), np.asarray(alb, float), np.asarray(alb if alb2 is None else alb2, float), fire*scale, ramp() if colors is None else colors, g, step, glow, seed)
    return out, (x0, y0, x1, y1)
