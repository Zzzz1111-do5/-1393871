"""第二部片子的地表颜色图：盐湖上的盐碱、碎石滩、水漫过的浅沟，石山的岩层和沟里的沙，行军路上的车辙。8192²，约 0.9 米一格。
FILM=<工作目录> python landcol.py [预览图]      → $FILM/assets/tread/w2_col.png（颜色，线性值按 sqrt 编码）"""
import numpy as np, cv2, os, sys, math, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from world import *
F = os.environ["FILM"]; N = 8192
def lerp(a, b, t): return a+(np.asarray(b, np.float32)-a)*t[..., None]
def setup():
    global Z, X0, Y0, C, ST, FANL, LD
    Z = np.load(F+"/terrain/w2.npz"); X0, Y0, C = float(Z["x0"]), float(Z["y0"]), float(Z["c"]); ST = Z["h"].shape[0]*C/N; rk = Z["rk"].astype(np.float32)/255; FANL = cv2.GaussianBlur(cv2.resize(rk, None, fx=0.25, fy=0.25, interpolation=cv2.INTER_AREA), (0, 0), 6.5); h0 = Z["h"]; gy, gx = np.gradient(h0, C); Z = dict(h=h0, sl=np.hypot(gx, gy).astype(np.float32), cnt=Z["cnt"].astype(np.float32), rk=rk, ws=Z["wash"].astype(np.float32)/255); LD = Land()
def tile(ij):
    """一块 1024²"""
    i, j = ij; T = 1024; xs = X0+(np.arange(i, i+T)+0.5)*ST; ys = Y0+(np.arange(j, j+T)+0.5)*ST; X, Y = np.meshgrid(xs.astype(np.float32), ys.astype(np.float32)); mu = (X-X0)/C-0.5; mv = (Y-Y0)/C-0.5; up = lambda a, k=1.0, m=cv2.INTER_CUBIC: cv2.remap(a, mu*k, mv*k, m, borderMode=cv2.BORDER_REPLICATE)
    def ns(f, o, sd, k=4): P = np.arange(-k, T+2*k, k); a, b = np.meshgrid(X0+(i+P+0.5)*ST, Y0+(j+P+0.5)*ST); q = fbm(a.ravel(), b.ravel(), f, o, sd).reshape(a.shape).astype(np.float32); u = (np.arange(T, dtype=np.float32)+k)/k; U, V = np.meshgrid(u, u); return cv2.remap(q, U, V, cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)
    sl, h, flow = up(Z["sl"]), up(Z["h"]), up(Z["cnt"]); rk = np.clip(up(Z["rk"]), 0, 1); wk = np.clip(up(Z["ws"]), 0, 1); kx = 8; P = np.arange(-kx, T+2*kx, kx); gX, gY = np.meshgrid(X0+(i+P+0.5)*ST, Y0+(j+P+0.5)*ST); s_ = LD.parts(gX.ravel(), gY.ravel())[1].reshape(gX.shape).astype(np.float32); u = (np.arange(T, dtype=np.float32)+kx)/kx; U, V = np.meshgrid(u, u); sand = np.clip(cv2.remap(s_, U, V, cv2.INTER_LINEAR), 0, 1)
    n1 = ns(1/310, 4, 111); n2 = ns(1/60, 4, 113, 2); n3 = ns(1/17, 3, 115, 2); n4 = ns(1/900, 3, 117); g = cv2.GaussianBlur(np.random.RandomState(i*31+j).rand(T, T).astype(np.float32), (0, 0), 0.8); g = (g-g.mean())/g.std(); one = np.ones((T, T, 1), np.float32); c3 = lambda *q: np.array(q, np.float32)*one
    # 沙丘
    du = c3(0.565, 0.385, 0.225); du = lerp(du, (0.455, 0.295, 0.165), 0.55*ss(n2, 0.45, 0.75)); du = lerp(du, (0.62, 0.44, 0.275), 0.5*ss(n1, 0.5, 0.8))
    # 盐湖：灰黄的泥板、发白的盐碱、深色碎石滩、水漫过留下的细沙浅沟（顺着地势往河谷汇）
    lk = lerp(c3(0.455, 0.365, 0.262), (0.560, 0.480, 0.375), ss(n4+0.25*(n2-0.5), 0.52, 0.72)); gr = ss(n1+0.35*(n3-0.5), 0.54, 0.70); lk = lerp(lk, (0.300, 0.232, 0.168), 0.80*gr); wx = 70*(n1-0.5)+16*(n2-0.5); q = np.sin((X*0.35+Y*0.94+wx*2.2)/34)*0.5+0.5; q2 = np.sin((X*0.62+Y*0.78+wx*3.1)/57+2)*0.5+0.5; ch = np.clip(ss(q, 0.93, 1.0)+0.8*ss(q2, 0.95, 1.0), 0, 1)*ss(n3, 0.35, 0.6)
    lk = lerp(lk, (0.555, 0.445, 0.315), 0.55*ch); lk = lerp(lk, (0.60, 0.53, 0.43), 0.6*ss(n3+0.4*(n2-0.5), 0.70, 0.84)*(1-gr)); lk = lk*(1+0.055*g*(0.5+gr))[..., None]; bs = (g > 2.45) & (n2 > 0.5); lk[bs] = (0.115, 0.105, 0.062)
    # 河谷：浅沙底、一道道水痕、岸边灌木
    wd = lerp(c3(0.52, 0.405, 0.275), (0.36, 0.275, 0.19), 0.6*ss(np.abs(np.sin((X*0.22+Y*0.5)/2.4+8*n2)), 0.72, 1.0)); wd = lerp(wd, (0.62, 0.52, 0.39), 0.5*ss(n3, 0.6, 0.8)); bank = np.exp(-((wk-0.45)/0.22)**2); wd[(g > 1.55) & (bank > 0.35) & (n2 > 0.42)] = (0.10, 0.10, 0.052); lk[(g > 1.75) & (bank > 0.25) & (n2 > 0.45)] = (0.10, 0.10, 0.052)
    # 石山：层理一条一条（按高度），陡处露岩、缓处落沙，沟底发亮
    b = h+7*n2+3*n3; lay = np.sin(b*2*math.pi/9.5)*0.5+0.5; lay2 = np.sin(b*2*math.pi/3.1+1)*0.5+0.5; ro = lerp(c3(0.232, 0.160, 0.112), (0.345, 0.238, 0.162), ss(lay, 0.55, 0.9)); ro = lerp(ro, (0.150, 0.105, 0.078), 0.7*ss(lay2, 0.75, 1.0)*ss(sl, 0.25, 0.6)); ro = lerp(ro, (0.415, 0.300, 0.200), 0.75*ss(sl, 0.42, 0.16)*ss(n2, 0.35, 0.65)); ro = lerp(ro, (0.50, 0.375, 0.255), 0.75*ss(flow, 2.2, 4.2)*ss(sl, 0.75, 0.3)); ro = ro*(1+0.10*g)[..., None]
    fan = ss(up(FANL, 0.25, cv2.INTER_LINEAR), 0.02, 0.5)*(1-rk); lk = lerp(lk, (0.355, 0.262, 0.180), 0.75*fan); lk = lerp(lk, (0.50, 0.385, 0.268), 0.8*fan*ss(flow, 1.0, 2.6)); c = lerp(lk, du, sand); c = lerp(c, ro, np.clip(rk*(1-wk), 0, 1)); c = lerp(c, wd, wk)
    # 行军路：十几道并排的旧车辙
    rd = np.zeros((T, T), np.float32); lt = np.zeros((T, T), np.float32); r = np.random.RandomState(3); P = ROAD.p; nn = ROAD.n; uv = lambda q: np.round(np.stack([(q[:, 0]-X0)/ST-i, (q[:, 1]-Y0)/ST-j], 1)*16).astype(np.int32)
    for k in range(16):
        o = r.normal(0, 7.5)+4*np.sin(np.arange(len(P))/r.uniform(14, 40)+r.rand()*6); a = float(r.uniform(0.35, 0.9))
        for sd in (-1.4, 1.4): cv2.polylines(rd, [uv(P+np.stack([-nn[:, 1], nn[:, 0]], 1)*(o+sd)[:, None])], False, a, 1, cv2.LINE_AA, 4)
    cv2.polylines(lt, [uv(P)], False, 1.0, int(26/ST), cv2.LINE_AA, 4); lt = cv2.GaussianBlur(lt, (0, 0), 7/ST); c = lerp(c, (0.545, 0.440, 0.320), 0.40*lt*(1-rk*0.5)); rd = cv2.GaussianBlur(rd, (0, 0), 0.55); c = lerp(c, (0.285, 0.215, 0.150), 0.55*np.clip(rd*1.4, 0, 1)); return i, j, (np.sqrt(np.clip(c, 0.01, 0.9))*255+0.5).astype(np.uint8)
def main():
    from concurrent.futures import ProcessPoolExecutor as PX
    t0 = time.time(); im = np.empty((N, N, 3), np.uint8)
    with PX(int(os.environ.get("NW", "2")), initializer=setup) as ex:
        for i, j, q in ex.map(tile, [(a, b) for b in range(0, N, 1024) for a in range(0, N, 1024)]): im[j:j+1024, i:i+1024] = q
    im = im[::-1, :, ::-1]; cv2.imwrite(F+"/assets/tread/w2_col.png", im, [cv2.IMWRITE_PNG_COMPRESSION, 2]); print("saved", round(time.time()-t0), "s", im.mean((0, 1)))
    if len(sys.argv) > 1: cv2.imwrite(sys.argv[1], cv2.resize(im[1400:6400, 1700:6700], (1500, 1500), interpolation=cv2.INTER_AREA), [1, 90])
if __name__ == "__main__": main()
