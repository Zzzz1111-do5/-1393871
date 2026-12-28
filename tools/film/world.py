"""第二部片子的战场：一个世界、一只钟。
地形是一张固定的高度函数（米，x 朝东、y 朝北，盐湖盆地面 z≈0），所有车的路线、开停、炮口指向、开火、中弹、烟幕都写在一张时间表里；
每个镜头只是「在 T 秒、从某个地方看过去」。所以烟柱、残骸、弹坑、太阳、射距在哪个镜头里都对得上。
python world.py map <出图>     画俯视图（路线、位置、射距）
python world.py check          核对：射界、遮蔽、射距、车速"""
import numpy as np, math, os, sys
from functools import lru_cache
rad = math.radians
def ss(x, a=0.0, b=1.0): t = np.clip((np.asarray(x, float)-a)/(b-a), 0, 1); return t*t*(3-2*t)

SUN_AZ, SUN_EL = 232.0, 14.0          # 太阳在西南，低：我方背光，对面迎着光
WIND = np.array([-4.3, 1.0, 0.0])     # 风从东南偏东吹来，烟往西飘
SUN = np.array([math.cos(rad(SUN_EL))*math.cos(rad(SUN_AZ)), math.cos(rad(SUN_EL))*math.sin(rad(SUN_AZ)), math.sin(rad(SUN_EL))])

# ================================================================ 地形
_nz = {}
def fbm(x, y, f, octv, seed, gain=0.55):
    """0..1，均值 0.5"""
    from scipy.ndimage import map_coordinates, spline_filter
    if seed not in _nz: _nz[seed] = spline_filter(np.random.RandomState(seed).rand(256, 256), order=3, mode="grid-wrap").astype(np.float32)
    g = _nz[seed]; s = 0; a = 0
    for i in range(octv): k = gain**i; q = f*2.03**i; s = s+k*map_coordinates(g, [y*q+17.3*i, x*q+5.1*i], order=3, mode="grid-wrap", prefilter=False); a += k
    return 0.5+(s/a-0.5)*1.25
def ridged(x, y, f, octv, seed):
    s = 0; a = 0; w = 1.0
    for i in range(octv): n = 1-np.abs(2*fbm(x+31*i, y-17*i, f*2.07**i, 1, seed+i)-1); n = n*n*w; w = np.clip(n*1.8, 0, 1); k = 0.5**i; s = s+n*k; a += k
    return s/a

class Poly:
    """折线的最近点：返回 (沿线长度, 带符号横距)"""
    def __init__(s, pts, step=4.0):
        from scipy.interpolate import CubicSpline; from scipy.spatial import cKDTree
        p = np.asarray(pts, float); t = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]; q = CubicSpline(t, p)(np.linspace(0, t[-1], int(t[-1]/step)+1)); s.p = q; s.t = np.r_[0, np.cumsum(np.linalg.norm(np.diff(q, axis=0), axis=1))]; g = np.gradient(q, axis=0); s.n = g/np.linalg.norm(g, axis=1, keepdims=True); s.kd = cKDTree(q); s.L = s.t[-1]
    def __call__(s, x, y, lim=1e9):
        d, i = s.kd.query(np.stack([x, y], 1), distance_upper_bound=lim); ok = i < len(s.p); u = np.zeros(len(x)); v = np.full(len(x), 1e6); j = i[ok]; r = np.stack([x[ok], y[ok]], 1)-s.p[j]; a = r[:, 0]*s.n[j, 0]+r[:, 1]*s.n[j, 1]; u[ok] = s.t[j]+a; v[ok] = -r[:, 0]*s.n[j, 1]+r[:, 1]*s.n[j, 0]; e = ok.copy(); e[ok] = (j == 0) & (a < 0) | (j == len(s.p)-1) & (a > 0); v[e] = np.sign(v[e]+1e-9)*np.hypot(v[e], np.where(u[e] < 0, u[e], u[e]-s.L)); return u, v

# 干河谷：从山口流出来，贴着西边往南，绕过我方沙脊西头
WADI = Poly([(-560, 3500), (-640, 3150), (-690, 2860), (-700, 2620), (-790, 2420), (-985, 2230), (-1130, 1980), (-1105, 1700), (-1230, 1440), (-1345, 1180), (-1270, 930), (-1305, 690), (-1390, 470), (-1370, 240), (-1450, 0), (-1560, -240), (-1600, -600)])
# 行军路：出山口、爬出河谷、斜着穿过盐湖往东
ROAD = Poly([(-560, 3500), (-640, 3150), (-685, 2860), (-660, 2640), (-560, 2430), (-400, 2230), (-210, 2095), (20, 2030), (260, 2005), (520, 1995), (820, 2010), (1200, 2060), (1700, 2160), (2400, 2300)])
def yc(x): return 13*np.sin(x/290+0.6)+7*np.sin(x/131+2.1)+2.6*np.sin(x/53+0.4)          # 我方沙脊的脊线
def hc(x):
    """脊线高度：中间十七八米，往两头落下去"""
    h = 17.0+1.5*np.sin(x/230+1.0)+0.7*np.sin(x/83+4.0)+0.25*np.sin(x/31); return h*(1-0.80*ss(np.abs(x-20), 520, 830))+1.2*ss(np.abs(x-20), 700, 900)

# 射击阵地：(脊线上的 x, 类型)。每辆车一个主阵地、一个预备阵地
POS = {"A1": -105.0, "A2": -35.0, "A3": 35.0, "A4": 105.0, "B1": -172.0, "B2": -70.0, "B4": 172.0, "C1": 215.0, "C2": 285.0, "C3": 355.0, "C4": 425.0, "D1": 250.0, "D2": 320.0, "D3": 390.0, "D4": 460.0, "F1": -548.0, "F2": -604.0}
PADZ = 1.50        # 停车面比前面的沙沿低多少（车体藏住，炮管刚好越过去）
def cub(a, u, v):
    """三次插值取样（a 已经过 spline_filter）；大数组走 cv2 分块，省时间"""
    from scipy.ndimage import map_coordinates
    return map_coordinates(a, [v, u], order=3, mode="nearest", prefilter=False)
class Land:
    """整片地：北边石山、盐湖、干河谷取自 landbake.py 冲刷过的高度图；我方沙脊、南边沙海、阵地用公式（脊线要锋利）"""
    def __init__(s, film=None):
        from scipy.ndimage import gaussian_filter, spline_filter
        F = film or os.environ["FILM"]; h = np.load(F+"/terrain/d3b.npy").astype(float); a = gaussian_filter(h, 1.3, mode="wrap"); b = gaussian_filter(h, 0.7, mode="wrap"); g = np.hypot(*np.gradient(a)); k = ss(g, 0.5, 1.6); s.du = spline_filter(a*(1-k)+b*k, order=3, mode="grid-wrap"); s.mods = []; s.crat = []
        r = np.random.RandomState(1); s.w = [(r.rand()*6.28, r.rand()*6.28, 2*math.pi/L, A) for L, A in ((61, .20), (37, .13), (19, .06), (9.7, .03), (5.3, .015), (2.9, .008))]
        p = F+"/terrain/w2s.npy"; z = np.load(F+"/terrain/w2.npz"); s.x0, s.y0, s.c = float(z["x0"]), float(z["y0"]), float(z["c"]); s.rk = z["rk"].astype(np.float32)/255; s.ws = z["wash"].astype(np.float32)/255
        if not os.path.exists(p) or os.path.getmtime(p) < os.path.getmtime(F+"/terrain/w2.npz"): np.save(p, spline_filter(z["h"].astype(np.float64), order=3, mode="nearest").astype(np.float32))
        s.h = np.load(p, mmap_mode="r"); s.pads = {k: (x, float(yc(x)), float(hc(x))) for k, x in POS.items() if k[0] != "F"}
    def dunes(s, x, y, cell, amp, off=(0, 0)):
        from scipy.ndimage import map_coordinates
        return map_coordinates(s.du, [(x+off[1])/cell, (y+off[0])/cell], order=3, mode="grid-wrap", prefilter=False)*amp      # 脊线大致东西向
    def fine(s, x, y):
        h = 0
        for a, p, k, A in s.w: h = h+A*np.sin((x*math.cos(a)+y*math.sin(a))*k+p+1.7*np.sin((y*math.cos(a)-x*math.sin(a))*k*0.61+p*2))
        return h
    def lin(s, a, x, y):
        import cv2; u = ((x-s.x0)/s.c-0.5).astype(np.float32); v = ((y-s.y0)/s.c-0.5).astype(np.float32); n = len(u); m = 30000; o = np.empty(n, np.float32)
        for i in range(0, n, m): o[i:i+m] = cv2.remap(a, u[i:i+m][None], v[i:i+m][None], cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)[0]
        return o
    def ridge(s, x, y):
        """我方沙脊：南坡缓、顶上一道锋利的沙沿、北面是陡落沙坡"""
        c = yc(x); H = hc(x); d = y-c; q = np.clip(-d/128, 0, 1); south = H*(1-q*q*(3-2*q)); sec = 0.55*np.sin((x+0.55*y)/11.5+1.6*np.sin(x/47)+0.8*np.sin(y/31))*ss(-d, 34, 75)*(1-ss(-d, 110, 150)); n = np.clip(d, 0, None); top = H-(n-0.25*(1-np.exp(-n/0.25)))*0.62; toe = 15*(fbm(x, y, 1/120, 2, 25)-0.5); ap = 0.6+3.4*np.exp(-np.maximum(n-20+toe, 0)/28); f = 1.2; north = ap+f*np.logaddexp(0, np.clip((top-ap)/f, -40, 60)); return np.where(d <= 0, south+sec, north), d
    def parts(s, x, y):
        """地面高度 + 各种地面的占比（沙、岩石、河谷）"""
        x = np.asarray(x, float); y = np.asarray(y, float); u = (x-s.x0)/s.c-0.5; v = (y-s.y0)/s.c-0.5; far = np.clip(np.maximum(np.maximum(s.x0+60-x, x-(-s.x0-60)), np.maximum(s.y0+60-y, y-(s.y0+7200-60)))/900, 0, 1); z0 = np.empty(len(x)); m = 400000
        for i in range(0, len(x), m): z0[i:i+m] = cub(s.h, u[i:i+m], v[i:i+m])
        rk = s.lin(s.rk, x, y)*(1-far); wk = s.lin(s.ws, x, y); rid, d = s.ridge(x, y); edge = 80*(fbm(x, y, 1/210, 3, 27)-0.5)
        sea = s.dunes(x, y, 3.0, 0.62, (300, 120)); sk = ss(-y, 95, 420); so = np.where(d <= 0, rid*(1-0.55*ss(-d, 60, 200)), rid); so = so*(1-sk*0.75)+sea*sk+1.5*sk
        s1 = ss(y+edge, 330, 90); fe = np.clip(ss(x, 1500, 2600)+ss(-x, 1950, 2900), 0, 1)*ss(y, -200, 400)*(1-rk); fd = s.dunes(x, y, 3.4, 0.55, (900, 40)); z = z0*(1-s1)+np.maximum(so, z0*0.3)*s1+fd*fe*(1-s1); wz = ss(wk, 0.0, 0.9); low = np.minimum(z0, 1.5); z = z*(1-wz)+(low if True else 0)*wz; z = z*(1-far)+far*(s.dunes(x, y, 3.8, 0.8, (100, 500))+2)
        sand = np.clip(s1+fe+far, 0, 1)*(1-wk); rock = np.clip(rk*(1-wk), 0, 1); return z+s.fine(x, y)*(0.22+0.78*np.maximum(sand, rock*0.5)), sand, rock, wk
    def pad_mod(s, x, y, z):
        for k, p in s.pads.items():
            px, py, H = p; ax = np.abs(x-px); d = y-(py+(yc(x)-yc(px))*0.35); ok = (ax < 13) & (d > -62) & (d < 1.5)
            if not ok.any(): continue
            dd = d[ok]; lipz = H-0.12; prof = np.interp(dd, [-62, -40, -30, -15.5, -4.6, -2.2, -0.6, 1.5], [-4.6, -3.75, -3.05, -PADZ, -PADZ, -0.85, 0.0, 0.0]); w = (1-ss(ax[ok], 3.1, 7.2))*ss(dd, -60, -42)*(1-ss(dd, -0.7, 1.2)); z[ok] = z[ok]*(1-w)+(lipz+prof)*w
            b = np.exp(-((ax[ok]-6.1)/1.5)**2)*ss(dd, -24, -14)*(1-ss(dd, -3.5, -0.5)); z[ok] += 0.42*b      # 推土铲推出来的两边土埂
        return z
    def __call__(s, x, y, mods=True):
        x = np.asarray(x, float); y = np.asarray(y, float); sh = np.broadcast(x, y).shape; X = np.broadcast_to(x, sh).ravel().copy(); Y = np.broadcast_to(y, sh).ravel().copy(); z = s.parts(X, Y)[0]; z = s.pad_mod(X, Y, z)
        if mods:
            for f in s.mods: z = f(X, Y, z)
        return z.reshape(sh)
    def mask(s, x, y): _, a, b, c = s.parts(np.asarray(x, float).ravel(), np.asarray(y, float).ravel()); return a, b, c
    def crater(s, cx, cy, r, dep):
        def f(x, y, h): d = np.hypot(x-cx, y-cy)/r; k = d < 2.2; q = d[k]; h = h.copy(); h[k] += -dep*np.maximum(0, 1-(q*1.15)**2)*(q < 0.87)+dep*0.33*np.exp(-((q-1.0)/0.20)**2)*(1+0.3*np.sin(7*np.arctan2(y[k]-cy, x[k]-cx))); return h
        s.mods.append(f); s.crat.append((cx, cy, r))
    def bump(s, cx, cy, r, hgt): s.mods.append(lambda x, y, h: h+hgt*np.exp(-((x-cx)**2+(y-cy)**2)/(2*r*r)))

def shade(land, x0, x1, y0, y1, W):
    """晕渲俯视图"""
    H = int(W*(y1-y0)/(x1-x0)); xs = np.linspace(x0, x1, W); ys = np.linspace(y1, y0, H); X, Y = np.meshgrid(xs, ys); z, a, b, c = land.parts(X.ravel(), Y.ravel()); z = land.pad_mod(X.ravel(), Y.ravel(), z.copy()).reshape(H, W); a, b, c = (q.reshape(H, W) for q in (a, b, c)); st = (x1-x0)/W; gy, gx = np.gradient(z, st); n = np.stack([-gx, gy, np.ones_like(gx)], -1); n /= np.linalg.norm(n, axis=-1, keepdims=True); L = np.array([SUN[0], SUN[1], 0.42]); L /= np.linalg.norm(L); s = np.clip(n@L, 0, 1)/L[2]; col = np.array([0.72, 0.66, 0.56])[None, None]*(1-np.clip(a+b+c, 0, 1))[..., None]+a[..., None]*np.array([0.80, 0.60, 0.38])+b[..., None]*np.array([0.48, 0.37, 0.29])+c[..., None]*np.array([0.60, 0.53, 0.43]); return np.clip(col*(0.35+0.65*s)[..., None], 0, 1)**0.85, z

if __name__ == "__main__":
    import cv2
    if sys.argv[1] == "map":
        W = int(sys.argv[3]) if len(sys.argv) > 3 else 1400; x0, x1, y0, y1 = -2100, 1700, -600, 3500; ld = Land(); im, z = shade(ld, x0, x1, y0, y1, W); im = (im[..., ::-1]*255).astype(np.uint8).copy(); P = lambda x, y: (int((x-x0)/(x1-x0)*W), int((y1-y)/(y1-y0)*im.shape[0])); print("z", z.min(), z.max())
        cv2.imwrite(sys.argv[2], im, [1, 90])
