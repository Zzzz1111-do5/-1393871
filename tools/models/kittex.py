"""载具细节零件的共用材质图（一张 1024：颜色 / 法线 / 粗糙度 / 金属度）。一个像素约一毫米，所有载具的小零件都用它，近看也是清楚的。
  python kittex.py 输出目录        写 c.png n.png r.png m.png、regions.json
漆面那几块是中性浅灰，装到车上时按那个位置的迷彩颜色染；其余（钢、橡胶、木头、帆布、玻璃）是本来的颜色。"""
import sys, os, json, numpy as np, cv2
N = 1024
# 名字: 左, 上, 宽, 高（像素）。漆面一组（要染色）：PAINT
REG = dict(paint=(0, 0, 448, 448), edge=(0, 448, 448, 20), weld=(0, 468, 448, 28), seam=(0, 496, 448, 16), grille=(0, 512, 224, 224), tread=(224, 512, 224, 224), cast=(0, 736, 288, 288),
           steel=(448, 0, 256, 256), dark=(704, 0, 192, 192), rubber=(896, 0, 128, 256), wood=(448, 256, 576, 96), cable=(448, 352, 576, 48), strap=(448, 400, 576, 48), canvas=(448, 448, 288, 288), khaki=(736, 448, 288, 288),
           net=(288, 736, 288, 288), rust=(576, 736, 192, 192), glass=(704, 192, 64, 64), clear=(768, 192, 64, 64), red=(832, 192, 32, 64), amber=(864, 192, 32, 64), brass=(576, 928, 96, 96), black=(672, 928, 96, 96), rope=(768, 736, 256, 48), bark=(768, 784, 256, 240))
PAINT = ("paint", "edge", "weld", "seam", "grille", "tread", "cast")
PXM = 1000.0      # 每米多少像素
def rs(k): return np.random.RandomState(k)
def fbm(h, w, f, seed, oct=4, gain=0.55, ax=1.0, ay=1.0):
    """可循环的分形噪声（0～1）：f = 横着几个周期"""
    r = rs(seed); o = np.zeros((h, w), np.float32); a = 1.0; s = 0.0; fy = max(1, int(round(f*h/w)))
    for i in range(oct):
        gx, gy = max(1, int(f*ax*2**i)), max(1, int(fy*ay*2**i)); g = r.rand(gy, gx).astype(np.float32); g = np.pad(g, ((2, 2), (2, 2)), mode="wrap"); G = cv2.resize(g, ((gx+4)*max(1, w//gx)+0, (gy+4)*max(1, h//gy)+0), interpolation=cv2.INTER_CUBIC); kx, ky = G.shape[1]/(gx+4), G.shape[0]/(gy+4); G = G[int(2*ky):int(2*ky)+int(gy*ky), int(2*kx):int(2*kx)+int(gx*kx)]; o += a*cv2.resize(G, (w, h), interpolation=cv2.INTER_LINEAR); s += a; a *= gain
    o /= s; return (o-o.min())/(o.max()-o.min()+1e-9)
def ss(x, a, b): t = np.clip((x-a)/(b-a), 0, 1); return t*t*(3-2*t)
def scratches(h, w, n, seed, lo=12, hi=90, th=1):
    r = rs(seed); m = np.zeros((h, w), np.float32)
    for _ in range(n): x, y = r.rand(2)*(w, h); a = r.rand()*np.pi; l = r.uniform(lo, hi); q = np.zeros_like(m); p = [(x+t*np.cos(a)*l+r.randn()*0.8, y+t*np.sin(a)*l+r.randn()*0.8) for t in (0, .33, .66, 1)]; cv2.polylines(q, [np.round(np.array(p)*8).astype(np.int32)], False, float(r.uniform(.3, 1)), th, cv2.LINE_AA, 3); m = np.maximum(m, q)
    return m
def chips(h, w, seed, cover, f=26):
    a = fbm(h, w, f, seed, 4, .7); b = fbm(h, w, 5, seed+1, 3); t = np.quantile(a+0.55*b, 1-cover); return ss(a+0.55*b, t, t+0.035)
class Atlas:
    def __init__(s): s.c = np.full((N, N, 3), .5, np.float32); s.h = np.zeros((N, N), np.float32); s.r = np.full((N, N), .7, np.float32); s.m = np.zeros((N, N), np.float32); s.n = np.zeros((N, N, 2), np.float32)
    def put(s, k, c, h=None, r=.7, m=0.0, amp=1.0):
        """c：线性颜色（h,w,3）；h：高度（毫米）；r、m：图或数"""
        x, y, w, hh = REG[k]; z = (slice(y, y+hh), slice(x, x+w)); s.c[z] = np.clip(c, 0, 1); s.r[z] = r; s.m[z] = m
        if h is not None:      # 高度 → 法线：一个像素一毫米
            g = np.pad(h.astype(np.float32), 1, mode="edge"); dx = (g[1:-1, 2:]-g[1:-1, :-2])/2*amp; dy = (g[2:, 1:-1]-g[:-2, 1:-1])/2*amp; l = np.sqrt(dx*dx+dy*dy+1); s.n[z] = np.stack([-dx/l, dy/l], -1)
def mix(a, b, t): return a*(1-t[..., None])+np.asarray(b, np.float32)*t[..., None]
def build():
    A = Atlas(); full = lambda k: (REG[k][3], REG[k][2])
    # ---- 漆：哑光、细橘皮、零星掉漆划痕
    def paint(h, w, seed, cov, scr):
        g = fbm(h, w, 60, seed, 2, .5); big = fbm(h, w, 4, seed+3, 3); v = .72*(1+.10*(big-.5)+.05*(g-.5)); c = np.repeat(v[..., None], 3, 2).astype(np.float32); hgt = .10*g; ch = chips(h, w, seed+5, cov); sc = scratches(h, w, scr, seed+9)*.8; c = mix(c, (.25, .20, .17), ch); c = mix(c, (.92, .90, .86), sc*.35); hgt = hgt-ch*.30-sc*.10; dust = ss(fbm(h, w, 9, seed+11, 4), .55, .95)*.18; c = mix(c, (.86, .76, .60), dust*(1-ch)); r = np.clip(.72+.10*(big-.5)-ch*.22-sc*.10+dust*.3, .3, .95); return c, hgt, r, ch*.55
    c, h, r, m = paint(*full("paint"), 1, .012, 26); A.put("paint", c, h, r, m)
    # ---- 棱边：漆磨掉了一截，露出底漆和钢
    H, W = full("edge"); y = (np.arange(H)[:, None]+.5)/H*2-1; a = fbm(H, W, 40, 21, 3, .6); wear = ss(a+.55*(1-np.abs(y))+.35*fbm(H, W, 6, 22, 2)-.35, .55, .75); c = np.full((H, W, 3), .74, np.float32); c = mix(c, (.36, .30, .25), wear); c = mix(c, (.60, .57, .53), ss(a, .72, .82)*wear); A.put("edge", c, -.25*wear, np.clip(.70-.28*wear, .3, .9), .65*wear)
    # ---- 焊缝：一鳞压一鳞，两边和板交界处发暗
    H, W = full("weld"); x = np.arange(W)[None]+.5; y = (np.arange(H)[:, None]+.5)/H*2-1; ph = x/5.6+2.0*y*y+.7*(fbm(H, W, 20, 31, 2)-.5); f = ph-np.floor(ph); bead = np.sqrt(np.clip(1-(y/.86)**2, 0, 1)); hgt = 3.2*bead+(.85*(1-f)**1.5)*bead+.35*fbm(H, W, 50, 32, 2); v = .70*(.52+.48*ss(1-np.abs(y), .02, .45))*(1-.26*ss(f, .72, 1.0)*bead); c = np.repeat(v[..., None], 3, 2).astype(np.float32); rs_ = ss(fbm(H, W, 14, 33, 3), .62, .8)*.35; c = mix(c, (.46, .28, .16), rs_); A.put("weld", c, hgt, .66+.12*(1-bead), .06)
    # ---- 板缝：中间一道黑缝，两边棱磨亮一线
    H, W = full("seam"); y = np.abs((np.arange(H)[:, None]+.5)/H*2-1)*np.ones((1, W)); gap = 1-ss(y, .16, .30); c = np.full((H, W, 3), .72, np.float32)*(.60+.40*ss(y, .30, .95))[..., None]; c = mix(c, (.45, .38, .32), ss(fbm(H, W, 34, 41, 3), .56, .7)*(ss(y, .26, .34)*(1-ss(y, .44, .60)))); c = mix(c, (.020, .018, .015), gap); A.put("seam", c, -2.6*gap, np.where(gap > .5, .95, .72), 0)
    # ---- 滤网：编织钢丝，孔是黑的
    H, W = full("grille"); X, Y = np.meshgrid(np.arange(W)+.5, np.arange(H)+.5); p = 11.2; a, b = np.abs((X/p) % 1-.5)*p, np.abs((Y/p) % 1-.5)*p; wa, wb = np.clip(1-(a/2.1)**2, 0, 1)**.5, np.clip(1-(b/2.1)**2, 0, 1)**.5; ov = np.where((np.floor(X/p)+np.floor(Y/p)) % 2 > 0, 1, -1); hh = np.maximum(wa*(1+.35*ov*(b < 3)), wb*(1-.35*ov*(a < 3))); w_ = (hh > .12).astype(np.float32); c = np.repeat((.66*(.55+.45*hh)*w_)[..., None], 3, 2); c = mix(c, (.012, .011, .010), 1-w_); A.put("grille", c, 2.4*hh, np.where(w_ > 0, .6, .95), .25*w_)
    # ---- 防滑板：两向交错的扁豆形凸条
    H, W = full("tread"); X, Y = np.meshgrid(np.arange(W)+.5, np.arange(H)+.5); p = 28.0; h2 = np.zeros((H, W), np.float32)
    for k in range(2):
        u, v = ((X+k*p/2) % p)-p/2, ((Y+k*p/2) % p)-p/2; a, b = ((u+v), (u-v)) if k else ((u-v), (u+v)); h2 = np.maximum(h2, np.clip(1-(a/20)**2-(b/5.6)**2, 0, 1)**.5)
    c, h, r, m = paint(H, W, 51, .01, 10); top = ss(h2, .45, .9); c = mix(c, (.40, .36, .33), top*ss(fbm(H, W, 20, 52, 3), .45, .6)*.75); A.put("tread", c*(.86+.14*ss(h2, 0, .3))[..., None], h+1.6*h2, r-.15*top, m+.3*top)
    # ---- 铸件：表面有砂型的麻坑
    H, W = full("cast"); a = fbm(H, W, 34, 61, 4, .7); b = fbm(H, W, 7, 62, 3); c, h, r, m = paint(H, W, 63, .012, 6); A.put("cast", c*(.93+.12*a)[..., None], 1.5*a+2.2*b, np.clip(r+.05, 0, .95), m)
    # ---- 裸钢：磨过的，带浮锈
    H, W = full("steel"); g = fbm(H, W, 80, 71, 3); b = fbm(H, W, 6, 72, 4); sc = scratches(H, W, 70, 73, 20, 150); rust = ss(b+.3*g, .74, .98); c = np.repeat((.30*(.85+.3*g))[..., None], 3, 2)*np.array([1.0, .985, .96]); c = mix(c, (.55, .54, .52), sc*.5); c = mix(c, (.20, .095, .045), rust*.8); A.put("steel", c, .15*g-.10*sc+.35*rust*g, np.clip(.42+.16*g+.40*rust-.08*sc, .2, .95), np.clip(.88-.75*rust, 0, 1))
    # ---- 发蓝 / 磷化的黑铁件
    H, W = full("dark"); g = fbm(H, W, 60, 81, 3); b = fbm(H, W, 7, 82, 3); ch = chips(H, W, 83, .03, 18); c = np.repeat((.055*(.8+.5*b))[..., None], 3, 2)*np.array([1, .98, .95]); c = mix(c, (.34, .32, .30), ch*.7+scratches(H, W, 24, 84)*.3); A.put("dark", c, .12*g-.15*ch, np.clip(.52+.12*g-.12*ch, .2, .9), .55+.3*ch)
    # ---- 橡胶
    H, W = full("rubber"); g = fbm(H, W, 40, 91, 4, .7); b = fbm(H, W, 5, 92, 3); c = np.repeat((.030*(.8+.6*g))[..., None], 3, 2); c = mix(c, (.33, .26, .18), ss(b+.25*g, .45, 1.0)*.42); A.put("rubber", c, .7*g, .90, 0)
    # ---- 木柄、木箱：顺纹
    H, W = full("wood"); g = fbm(H, W, 3, 101, 5, .75, 1, 14); gr = fbm(H, W, 2, 102, 3, .6, 1, 5); ln = ss(g, .60, .78); c = np.array([.235, .145, .075], np.float32)*(.65+.75*gr)[..., None]; c = mix(c, (.075, .045, .025), ln*.75); gry = ss(fbm(H, W, 6, 103, 3), .5, 1)*.45; c = mix(c, (.30, .265, .22), gry); A.put("wood", c, -.9*ln+.4*g, .80, 0)
    # ---- 钢缆：六股拧在一起，油泥夹着锈
    def twist(k, n, slope, seed, base, dirt, met, amp):
        H, W = full(k); X, Y = np.meshgrid(np.arange(W)+.5, np.arange(H)+.5); q = Y/H*n+X/slope*n/H*1.0; f = np.abs((q % 1)*2-1); st = np.sqrt(np.clip(1-f**2, 0, 1)); fine = .5+.5*np.sin((Y*1.9-X*.9)*1.15); g = fbm(H, W, 12, seed, 3); c = np.array(base, np.float32)*(.35+.85*st*(.75+.35*fine))[..., None]; c = mix(c, dirt, ss(g, .45, .85)*.55); return (c, amp*st+.5*fine*st, np.clip(.62+.25*g, 0, .95), met*st)
    c, h, r, m = twist("cable", 3, .62, 111, (.20, .185, .165), (.115, .065, .035), .65, 3.4); A.put("cable", c, h, r, m)
    c, h, r, m = twist("rope", 3, .5, 116, (.34, .27, .17), (.16, .12, .075), 0, 3.2); A.put("rope", c, h, np.maximum(r, .85), 0)
    # ---- 编织带
    H, W = full("strap"); X, Y = np.meshgrid(np.arange(W)+.5, np.arange(H)+.5); t = .5+.5*np.sin(X*2*np.pi/4.0+np.pi*(np.floor(Y/3) % 2)); e = 1-ss(np.abs(Y/H*2-1), .88, .97); c = np.array([.115, .108, .062], np.float32)*(.62+.55*t)[..., None]*(.55+.45*e)[..., None]; c = mix(c, (.32, .26, .18), ss(fbm(H, W, 10, 121, 3), .55, 1)*.4); A.put("strap", c, .8*t+1.0*e, .92, 0)
    # ---- 帆布：两种颜色，细布纹加大褶子
    for k, col, sd in (("canvas", (.092, .090, .050), 131), ("khaki", (.245, .195, .120), 141)):
        H, W = full(k); X, Y = np.meshgrid(np.arange(W)+.5, np.arange(H)+.5); we = .25*(np.sin(X*2*np.pi/3.0)+np.sin(Y*2*np.pi/3.0))+.5; f1 = fbm(H, W, 2, sd, 3, .5, 1, 2); f2 = np.abs(fbm(H, W, 3, sd+1, 2, .5, 1, 1.6)-.5)*2; fold = 9.0*f1+2.6*(1-f2)**2.5; c = np.array(col, np.float32)*(.72+.35*we)[..., None]*(.86+.28*f1)[..., None]; c = mix(c, (.36, .29, .20), ss(fbm(H, W, 6, sd+2, 4), .5, 1)*.38); A.put(k, c, .45*we+fold, .93, 0)
    # ---- 伪装网 / 麻布条：一团碎叶
    H, W = full("net"); r_ = rs(151); c = np.full((H, W, 3), .022, np.float32); hh = np.zeros((H, W), np.float32); P_ = [(.082, .088, .040), (.050, .060, .028), (.155, .125, .072), (.215, .175, .110)]
    for i in range(2600):
        x, y = r_.rand(2)*(W, H); a = r_.rand()*np.pi*2; l, w_ = r_.uniform(8, 22), r_.uniform(3, 7); q = np.array([[-l, 0], [0, -w_], [l, 0], [0, w_]])/2; R = np.array([[np.cos(a), -np.sin(a)], [np.sin(a), np.cos(a)]]); pts = np.round((q@R.T+(x, y))*8).astype(np.int32); cv2.fillConvexPoly(c, pts, tuple(float(v*r_.uniform(.7, 1.25)) for v in P_[r_.randint(4)]), cv2.LINE_AA, 3); cv2.fillConvexPoly(hh, pts, float(1+i/900), cv2.LINE_AA, 3)
    A.put("net", c, cv2.GaussianBlur(hh, (0, 0), .8)*1.3, .95, 0)
    # ---- 锈铁（排气管、废件）
    H, W = full("rust"); g = fbm(H, W, 30, 161, 5, .7); b = fbm(H, W, 5, 162, 4); c = mix(np.repeat((.10*(.7+.6*g))[..., None], 3, 2)*np.array([1.5, .72, .40]), (.27, .125, .055), ss(b, .4, .9)); c = mix(c, (.05, .035, .028), ss(g, .62, .9)*.7); A.put("rust", c, 1.3*g, .93, .15)
    # ---- 玻璃、灯罩、铜、黑塑料、树皮
    H, W = full("glass"); y = np.linspace(0, 1, H)[:, None]*np.ones((1, W)); A.put("glass", np.stack([.012+.020*y, .020+.030*y, .026+.034*y], -1), None, .07, 0)
    H, W = full("clear"); X, Y = np.meshgrid(np.arange(W), np.arange(H)); rib = .5+.5*np.sin(X*2*np.pi/8); d = np.hypot(X/W*2-1, Y/H*2-1); A.put("clear", np.repeat((.58-.20*ss(d, .3, 1)+.12*rib)[..., None], 3, 2)*np.array([1, .97, .90]), 1.2*rib, .10, .35)
    for k, col in (("red", (.30, .012, .010)), ("amber", (.50, .16, .012))): H, W = full(k); X, Y = np.meshgrid(np.arange(W), np.arange(H)); rib = .5+.5*np.sin(Y*2*np.pi/6); A.put(k, np.array(col, np.float32)*(.75+.5*rib)[..., None], 1.0*rib, .16, 0)
    H, W = full("brass"); g = fbm(H, W, 30, 171, 3); A.put("brass", np.array([.46, .29, .11], np.float32)*(.6+.6*g)[..., None], .2*g, .36+.2*g, .9)
    H, W = full("black"); g = fbm(H, W, 40, 181, 3); A.put("black", np.repeat((.028*(.8+.5*g))[..., None], 3, 2), .25*g, .62, 0)
    H, W = full("bark"); g = fbm(H, W, 3, 191, 5, .7, 1, 9); k = ss(g, .5, .72); c = np.array([.150, .105, .070], np.float32)*(.6+.8*fbm(H, W, 8, 192, 3))[..., None]; c = mix(c, (.040, .028, .020), k*.85); A.put("bark", c, 4.5*(1-k)+1.2*g, .95, 0)
    return A
def srgb(c): c = np.clip(c, 0, 1); return np.where(c <= .0031308, c*12.92, 1.055*c**(1/2.4)-.055)
def write(d):
    A = build(); os.makedirs(d, exist_ok=True); cv2.imwrite(d+"/c.png", (srgb(A.c)[..., ::-1]*255+.5).astype(np.uint8)); z = np.sqrt(np.clip(1-(A.n**2).sum(-1), 0, 1)); cv2.imwrite(d+"/n.png", (np.stack([z*.5+.5, A.n[..., 1]*.5+.5, A.n[..., 0]*.5+.5], -1)*255+.5).astype(np.uint8)); cv2.imwrite(d+"/r.png", (A.r*255+.5).astype(np.uint8)); cv2.imwrite(d+"/m.png", (A.m*255+.5).astype(np.uint8)); json.dump(REG, open(d+"/regions.json", "w")); return A
if __name__ == "__main__": write(sys.argv[1]); print("好了", sys.argv[1])
