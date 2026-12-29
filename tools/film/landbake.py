"""第二部片子的大地形：先搭出石山、山口、盐湖、干河谷、沙海的雏形，再用水滴冲刷出沟壑和冲积扇，存成 2 米一格的高度图；
同时画一张 1 米一格的地表颜色图（盐碱、碎石、细沙、水冲的浅沟、车辙）。
FILM=<工作目录> python landbake.py          → $FILM/terrain/w2.npz、$FILM/assets/tread/w2_col.png"""
import numpy as np, numba as nb, math, os, sys, time, cv2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from world import fbm, ridged, ss, Poly, WADI, ROAD, yc, hc, SUN
from scipy.ndimage import gaussian_filter
F = os.environ["FILM"]; X0, Y0, N, C = -3600.0, -1600.0, 3600, 2.0      # 左下角、格数、格距
SP_W = Poly([(-3300, 3700), (-2500, 3500), (-1960, 3260), (-1520, 3060), (-1240, 2960), (-1040, 2830)]); SP_W2 = Poly([(-1620, 3080), (-1580, 2820), (-1700, 2640)]); SP_E = Poly([(-330, 3260), (-160, 3040), (150, 3000), (520, 3150), (980, 3300), (1600, 3420), (2300, 3640), (3400, 3900)]); SP_E2 = Poly([(-120, 3040), (-190, 2860), (-330, 2740)]); SP_E3 = Poly([(700, 3220), (800, 3000), (740, 2860)]); FAR = Poly([(-3500, 5000), (-1500, 4700), (-300, 4900), (900, 4650), (2400, 5000), (3500, 4900)])

def raw(x, y):
    sh = x.shape; x = x.ravel(); y = y.ravel(); wx = 170*(fbm(x, y, 1/520, 4, 41)-0.5)+50*(fbm(x, y, 1/120, 3, 43)-0.5); wy = 170*(fbm(x, y, 1/520, 4, 42)-0.5)+50*(fbm(x, y, 1/120, 3, 44)-0.5); X = x+wx; Y = y+wy
    hill = np.zeros(len(x)); rk = np.zeros(len(x)); rg = ridged(X, Y, 1/360, 5, 61); bl = fbm(x, y, 1/260, 3, 67)
    for sp, wd, A, e0 in ((SP_W, 430, 128, 0.0), (SP_W2, 210, 74, 0.0), (SP_E, 400, 118, 0.0), (SP_E2, 200, 70, 0.0), (SP_E3, 230, 78, 0.0), (FAR, 700, 210, 0.0)):
        u, v = sp(X, Y); d = np.where(np.abs(v) > 1e5, 1e6, np.hypot(np.abs(v), np.maximum(0, np.maximum(-u, u-sp.L)))); q = np.clip(1-d/(wd*(0.72+0.56*bl)), 0, 1); h = A*q**0.80*(0.50+0.80*rg); hill = np.maximum(hill, h); rk = np.maximum(rk, ss(q, 0.0, 0.05))
    u, v = WADI(x, y); av = np.abs(v); gap = ss(av, 30, 135); hill = hill*gap; rk = rk*ss(av, 30, 60)
    bed = hill/11+1.4*(fbm(x, y, 1/200, 2, 71)-0.5); k = np.floor(bed); fr = bed-k; hill = np.where(hill > 1, 0.62*hill+0.38*np.maximum((k+ss(fr, 0.35, 0.95)-1.4*(fbm(x, y, 1/200, 2, 71)-0.5))*11, 0), hill)
    lake = 0.75*(fbm(x, y, 1/520, 3, 21)-0.5)+0.26*(fbm(x, y, 1/80, 2, 23)-0.5); fall = 1.8*(1-np.exp(-av/420.0)); # 盐湖往河谷微微倾
    return (lake+fall+np.maximum(hill, 0)).reshape(sh), rk.reshape(sh), u.reshape(sh), v.reshape(sh)

@nb.njit(cache=True, fastmath=True)
def droplets(h, hard, sx, sy, seed, cap=3.2, dep=0.28, ero=0.32, inert=0.06, evap=0.012, life=110, cell=2.0):
    """一滴一滴往下冲；返回经过次数（画浅沟用）和净沉积"""
    np.random.seed(seed); H, W = h.shape; cnt = np.zeros((H, W), np.float32); net = np.zeros((H, W), np.float32); R = 2; ker = np.zeros((5, 5), np.float32); s = 0.0
    for a in range(-2, 3):
        for b in range(-2, 3): ker[a+2, b+2] = max(0.0, 2.6-math.sqrt(a*a+b*b)); s += ker[a+2, b+2]
    ker /= s
    for n in range(len(sx)):
        x = sx[n]+np.random.random(); y = sy[n]+np.random.random(); dx = 0.0; dy = 0.0; v = 1.0; w = 1.0; sed = 0.0
        for t in range(life):
            i = int(x); j = int(y)
            if i < 3 or j < 3 or i >= W-4 or j >= H-4: break
            fx = x-i; fy = y-j; a = h[j, i]; b = h[j, i+1]; c = h[j+1, i]; d = h[j+1, i+1]; gx = ((b-a)*(1-fy)+(d-c)*fy)/cell; gy = ((c-a)*(1-fx)+(d-b)*fx)/cell; z = a*(1-fx)*(1-fy)+b*fx*(1-fy)+c*(1-fx)*fy+d*fx*fy; dx = dx*inert-gx*(1-inert); dy = dy*inert-gy*(1-inert); l = math.sqrt(dx*dx+dy*dy)
            if l < 1e-7: break
            dx /= l; dy /= l; x2 = x+dx; y2 = y+dy; i2 = int(x2); j2 = int(y2)
            if i2 < 3 or j2 < 3 or i2 >= W-4 or j2 >= H-4: break
            fx2 = x2-i2; fy2 = y2-j2; z2 = h[j2, i2]*(1-fx2)*(1-fy2)+h[j2, i2+1]*fx2*(1-fy2)+h[j2+1, i2]*(1-fx2)*fy2+h[j2+1, i2+1]*fx2*fy2; dz = z2-z; cnt[j, i] += w; C_ = max(-dz/cell, 0.004)*v*w*cap
            if dz > 0 or sed > C_:
                q = min(min(dz, sed), 0.25) if dz > 0 else min((sed-C_)*dep, 0.06); sed -= q; h[j, i] += q*(1-fx)*(1-fy); h[j, i+1] += q*fx*(1-fy); h[j+1, i] += q*(1-fx)*fy; h[j+1, i+1] += q*fx*fy; net[j, i] += q
            else:
                q = min(min((C_-sed)*ero*hard[j, i], -dz*0.45), 0.12); sed += q
                for a_ in range(-2, 3):
                    for b_ in range(-2, 3): h[j+a_, i+b_] -= q*ker[a_+2, b_+2]
                net[j, i] -= q
            v = math.sqrt(max(v*v-dz*3.0, 0.01)); v = min(v, 5.0); w *= 1-evap; x = x2; y = y2
    return cnt, net

@nb.njit(cache=True, fastmath=True)
def talus(h, k, cell, it):
    """太陡的坡往下塌成碎石坡"""
    H, W = h.shape
    for n in range(it):
        for j in range(1, H-1):
            for i in range(1, W-1):
                m = 0.0; a = 0; b = 0
                for q in range(4):
                    dj = (0, 0, 1, -1)[q]; di = (1, -1, 0, 0)[q]; d = h[j, i]-h[j+dj, i+di]
                    if d > m: m = d; a = dj; b = di
                e = m-k[j, i]*cell
                if e > 0: h[j, i] -= e*0.35; h[j+a, i+b] += e*0.35

def clean(h):
    """个别格子被冲成深坑：和周围差太多的换成周围的中位数"""
    for _ in range(4): m = cv2.medianBlur(h.astype(np.float32), 5); h = np.where((h < m-2.5) | (h > m+6), m, h).astype(np.float32)
    return np.maximum(h, -6.0)

def main():
    from concurrent.futures import ProcessPoolExecutor as PX
    t0 = time.time(); Nc = N//2; Cc = C*2; xs = X0+(np.arange(Nc)+0.5)*Cc; ys = Y0+(np.arange(Nc)+0.5)*Cc; Xg, Yg = np.meshgrid(xs, ys)      # 大形在 4 米格上算，再放大到 2 米
    with PX(4) as ex: R_ = list(ex.map(raw, *zip(*[(Xg[a:a+225], Yg[a:a+225]) for a in range(0, Nc, 225)])))
    up = lambda a: cv2.resize(a.astype(np.float32), (N, N), interpolation=cv2.INTER_CUBIC); h, rk, U = [up(np.concatenate([q[i] for q in R_])) for i in range(3)]; V = np.concatenate([q[3] for q in R_]); V = up(np.clip(V, -900, 900)); xs = X0+(np.arange(N)+0.5)*C; ys = Y0+(np.arange(N)+0.5)*C; Xg, Yg = np.meshgrid(xs.astype(np.float32), ys.astype(np.float32)); lo = lambda f, o, sd, k=8: cv2.resize(fbm(*[q.ravel() for q in np.meshgrid(xs[k//2::k], ys[k//2::k])], f, o, sd).reshape(N//k, N//k).astype(np.float32), (N, N), interpolation=cv2.INTER_CUBIC)
    fh = gaussian_filter(np.minimum(h, 45), 42)*0.36; h = h+fh*(1-np.clip(h/30, 0, 1))*ss(np.abs(V), 20, 160)       # 山脚往外铺开的缓坡
    print("raw", round(time.time()-t0), "s", h.min(), h.max(), flush=True); u, v, av = U, V, np.abs(V)
    # 干河谷：宽窄不匀、岸有缺口
    nw = lo(1/46, 3, 91, 4); hw = 14+4*np.sin(u/170)+3*np.sin(u/61+1)+7*(nw-0.5); bk = 7.0+3.5*np.sin(u/97+np.sign(v))+4*(nw-0.5); dep = 4.7*ss(u, 150, 650)*(1-0.45*ss(u, 3900, 4400)); wash = 1-ss(av, hw, hw+np.maximum(bk, 3.5)); wash = np.where(av > 200, 0, wash); lev = 0.5*np.exp(-((av-hw-bk-4)/6.0)**2)*ss(u, 250, 700)*(rk < 0.3); zb = np.minimum(h, 2.4+0.02*np.maximum(h, 0)); h = h*(1-wash)+(zb-dep)*wash+lev
    # 冲刷
    r = np.random.RandomState(3); hard = np.where(rk > 0.1, 0.55+0.9*(np.sin((h+5*lo(1/300, 2, 73))*2*math.pi/16)*0.5+0.5), 1.0).astype(np.float32); h = h.astype(np.float32); p = gaussian_filter((rk > 0.05).astype(np.float32), 30)[::1]; w = p*(h > 1.2); idx = np.flatnonzero(r.rand(N*N).reshape(N, N) < np.clip(w*1.1, 0, 1)); near = np.flatnonzero((r.rand(N*N).reshape(N, N) < 0.22) & (av > hw+4) & (av < 170) & (Yg > -400) & (Yg < 2700)); cnt = np.zeros((N, N), np.float32); net = np.zeros((N, N), np.float32)
    for rep in range(3):
        q = np.concatenate([idx, near]) if rep < 2 else idx; r.shuffle(q); a, b = droplets(h, hard, (q % N).astype(np.float64), (q//N).astype(np.float64), rep+1); cnt += a; net += b; print("rain", rep, len(q), round(time.time()-t0), "s", flush=True)
    print('range', h.min(), h.max()); k = np.where(hard > 1.1, 1.6, 0.85).astype(np.float32); talus(h, k, C, 12); h = clean(h)
    np.savez(F+"/terrain/w2.npz", h=h.astype(np.float32), rk=(np.clip(rk, 0, 1)*255).astype(np.uint8), wash=(np.clip(wash*ss(u, 100, 400), 0, 1)*255).astype(np.uint8), cnt=np.log1p(cnt).astype(np.float16), net=net.astype(np.float16), x0=X0, y0=Y0, c=C); print("saved", round(time.time()-t0), "s", flush=True)
if __name__ == "__main__": main()
