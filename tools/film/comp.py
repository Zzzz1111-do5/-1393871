"""合成：Cycles 底图 + 深度 → 雾霭、体积烟火、曳光、火花、热浪、光晕、炮长镜、调色。
FILM=.. python comp.py s05a --in <EXR 目录> --out <PNG 目录> [--frames ...] [--w 1920]"""
import numpy as np, numba as nb, cv2, json, os, sys, math, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import volren as V
F = os.environ["FILM"]; FPS = 24.0; SKY = json.load(open(F+"/assets/sky.json")); FONT = "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc"
rad = math.radians
def ss(x, a, b): t = np.clip((x-a)/(b-a), 0, 1); return t*t*(3-2*t)
MF = 12000.0      # 距离那一层记到多远（米），和 lib.MIST 一致；再远的算天空

# ---------------- 读写 / 色彩 ----------------
def leaves(M):
    """灌木叶子透光，距离那一层在叶子上全是噪点（好多正好是 0）：找出这些地方，前面算它脚下那块地面的距离，后面算同一行左右两边露出来的东西的距离，再估出每个像素有几成是后面"""
    k = cv2.boxFilter((M <= 1e-6).astype(np.float32), -1, (9, 9)) > 0.05
    if not k.any(): return M, None, None, None, None
    from scipy.ndimage import median_filter as mf; k = cv2.dilate(k.astype(np.uint8), np.ones((5, 5), np.uint8)); H, W = M.shape; n, lab, st, _ = cv2.connectedComponentsWithStats(k); k = k > 0; F = M.copy(); B = M.copy()
    for i in range(1, n):          # 一丛一丛来：每一列取脚下那处干净地面的距离，左右再取中位数
        x, y, w, h = st[i, :4]; L = lab[y:y+h, x:x+w] == i; b = y+h-L[::-1].argmax(0)+3; X = np.arange(x, x+w); ok = (b+7 < H) & ~k[np.minimum(b+7, H-1), X]
        if ok.any(): v = np.interp(X, X[ok], np.median(np.stack([M[b[ok]+r, X[ok]] for r in range(8)]), 0))
        else: g = np.flatnonzero(~k[y+h-1]); v = np.interp(X, g, M[y+h-1, g]) if len(g) else np.full(w, 0.005)          # 一直到画面底边的：同一行左右两边的地面接上
        q = F[y:y+h, x:x+w]; q[L] = np.broadcast_to(mf(v, min(w, 41) | 1, mode="nearest"), L.shape)[L]; o = np.full((h, 2), np.nan)
        for r in range(h):
            for z, a in enumerate((np.arange(max(0, x-9), x), np.arange(x+w, min(W, x+w+9)))): a = a[~k[y+r, a]]; o[r, z] = np.median(M[y+r, a]) if len(a) else np.nan
        o = np.where(np.isnan(o), o[:, ::-1], o); g = np.flatnonzero(~np.isnan(o[:, 0]))
        if not len(g): continue
        o = np.stack([np.interp(np.arange(h), g, o[g, z]) for z in (0, 1)], 1); t = np.linspace(0, 1, w)[None]; B[y:y+h, x:x+w][L] = (o[:, :1]*(1-t)+o[:, 1:]*t)[L]
    F = F.astype(np.float32); B = np.maximum(B, F).astype(np.float32); m = cv2.blur(M, (7, 7)); S = np.clip((m-F)/np.maximum(1-F, 0.02), 0, 1); Q = np.clip(np.minimum(m, B)/np.maximum(B, 1e-6), 0, 1); Q = cv2.GaussianBlur(np.where(k, Q, 1).astype(np.float32), (0, 0), 3.0); return F, k, np.where(S < 0.12, 0, S).astype(np.float32), Q, B
def load(p, far=900.0, CM=None):
    """底图、距离（米）、天空占比 S（抗锯齿边缘、履带缝、旋翼残影里透出多少天）。far：地形最远到哪（再远的“中间距离”只能是物体和天空混出来的）"""
    if CM is not None: C, M = CM
    else:
        import OpenEXR; f = OpenEXR.File(p); C = M = None
        for part in f.parts:
            for k, c in part.channels.items():
                if "ombined" in k: C = c.pixels[..., :3]
                elif "Mist" in k: M = c.pixels
    M = M.astype(np.float32); FL, leaf, SL, QL, BL = leaves(M); M = M if leaf is None else np.where(leaf, BL, M).astype(np.float32); K = np.ones((3, 3), np.uint8)
    c = cv2.morphologyEx(M, cv2.MORPH_CLOSE, np.ones((7, 7), np.uint8)); nn, lab, st, _ = cv2.connectedComponentsWithStats((M < c*0.6).astype(np.uint8), connectivity=8); q = np.flatnonzero(st[1:, 4] < 30)+1      # 零星几个像素的距离坏点（远处的车被运动模糊抹开留下的）：不管的话雾里会冒出小黑点
    if len(q): M = np.where(np.isin(lab, q), c, M).astype(np.float32)
    n = cv2.erode(M, K); S = np.clip((M-n)/np.maximum(1-n, 0.02), 0, 1)*(cv2.dilate(M, K) > 0.97)
    if far: w = cv2.erode(M, np.ones((61, 61), np.uint8)); S = np.where(M*MF > far, np.clip((M-w)/np.maximum(1-w, 0.02), 0, 1), S)
    global EDGE, RAW; RAW = M; f_ = cv2.dilate(M, K); cv = np.where(f_ > n*1.25+0.0005, (M-n)/np.maximum(f_-n, 1e-6), 0).astype(np.float32); cv = np.clip(cv2.GaussianBlur(cv, (0, 0), 0.6), 0, 1); cv = np.where(cv > 0.03, cv, 0); EDGE = (np.where(leaf, QL, cv).astype(np.float32) if leaf is not None else cv.astype(np.float32), cv2.GaussianBlur((np.where(leaf, BL, f_) if leaf is not None else f_)*MF, (0, 0), 0.5).astype(np.float32))      # 轮廓上的像素：有几成是后面的东西、后面有多远（烟火按这个比例混，不出锯齿）
    if leaf is not None: S = np.where(leaf, SL, S)
    S = np.where(M > 0.985, 1.0, S).astype(np.float32); M = np.where((EDGE[0] > 0.03) & (EDGE[0] < 0.97) & (~leaf if leaf is not None else True), n, M).astype(np.float32)      # 轮廓上混出来的「中间距离」：算前面那样东西的，后面那份按比例另外混
    if leaf is not None: M = np.where(leaf & (QL <= 0.45), FL, M).astype(np.float32)      # 叶子稀的地方（还有被运动模糊抹开的）：雾和扬沙按后面的地面算，只有密实的那一团才算灌木
    e = cv2.morphologyEx(M, cv2.MORPH_OPEN, np.ones((17, 17), np.uint8)); n, lab, st, _ = cv2.connectedComponentsWithStats((M > e+np.maximum(0.00012, 0.012*e)).astype(np.uint8), connectivity=8); q = np.flatnonzero(st[1:, 4] < 420)+1      # 履带缝、车缝里露出来的一小块远处：按旁边的车身算距离，不然爆炸的火光会从那儿漏成白方块
    if len(q): M = np.where(np.isin(lab, q), e, M).astype(np.float32)
    return np.maximum(np.nan_to_num(C.astype(np.float32)), 0), M*MF, S
_M = np.array([[0.842479062253094, 0.0784335999999992, 0.0792237451477643], [0.0423282422610123, 0.878468636469772, 0.0791661274605434], [0.0423756549057051, 0.0784336, 0.879142973793104]]); _I = np.linalg.inv(_M)
def agx(x, sat=1.25, power=1.18, off=0.0):
    x = np.maximum(x@_M.T.astype(np.float32), 1e-10); x = np.clip((np.log2(x)+12.47393)/(4.026069+12.47393), 0, 1); x2 = x*x; x4 = x2*x2; x = 15.5*x4*x2-40.14*x4*x+31.96*x4-6.868*x2*x+0.4298*x2+0.1191*x-0.00232
    x = np.maximum(x+off, 0)**power; l = (x@np.array([0.2126, 0.7152, 0.0722], np.float32))[..., None]; x = l+sat*(x-l); return np.clip(x@_I.T.astype(np.float32), 0, 1)

EDGE = RAW = None
@nb.njit(cache=True, fastmath=True, inline="always")
def _pick(lo, dl, fx, fy, x0, y0, d, R):
    """半分辨率烟雾里取一个点：附近的样本按距离远近、深度像不像加权"""
    h, w, _ = lo.shape; hh, hw = dl.shape; i = int(np.floor(fx)); j = int(np.floor(fy)); a = 0.0; r = 0.0; g = 0.0; b = 0.0; ws = 1e-9; m = 99.0
    for jj in range(j+1-R, j+1+R):
        for ii in range(i+1-R, i+1+R):
            wt = max(0.0, R-abs(ii-fx))*max(0.0, R-abs(jj-fy)); jy = min(max(jj+y0, 0), hh-1); ix = min(max(ii+x0, 0), hw-1); e = abs(np.log(max(dl[jy, ix], 0.05))-d); m = min(m, e if wt > 0 else 99.0); wt = wt/(0.004+e)+1e-7; ws += wt
            if ii < 0 or jj < 0 or ii >= w or jj >= h: continue
            r += wt*lo[jj, ii, 0]; g += wt*lo[jj, ii, 1]; b += wt*lo[jj, ii, 2]; a += wt*lo[jj, ii, 3]
    return r/ws, g/ws, b/ws, a/ws, m
@nb.njit(cache=True, fastmath=True, inline="always")
def _pick1(lo, dl, fx, fy, d, R):
    h, w = lo.shape; i = int(np.floor(fx)); j = int(np.floor(fy)); a = 0.0; ws = 1e-9; m = 99.0
    for jj in range(j+1-R, j+1+R):
        for ii in range(i+1-R, i+1+R):
            wt = max(0.0, R-abs(ii-fx))*max(0.0, R-abs(jj-fy)); jy = min(max(jj, 0), h-1); ix = min(max(ii, 0), w-1); e = abs(np.log(max(dl[jy, ix], 0.05))-d); m = min(m, e if wt > 0 else 99.0); wt = wt/(0.01+e)+1e-7; ws += wt; a += wt*lo[jy, ix]
    return a/ws, m
@nb.njit(cache=True, fastmath=True, parallel=True)
def _upsh(lo, dl, dh, s, cv, df):
    """烟影（半分辨率）按前后关系放大：贴着车的那一圈地面也要压暗，不然车周围会有一道亮边"""
    H, W = dh.shape; o = np.empty((H, W), np.float32)
    for y in nb.prange(H):
        fy = (y+0.5)/s-0.5
        for x in range(W):
            fx = (x+0.5)/s-0.5; d = np.log(max(dh[y, x], 0.05)); a, m = _pick1(lo, dl, fx, fy, d, 2)
            if m > 0.08: a, m = _pick1(lo, dl, fx, fy, d, 4)
            q = cv[y, x]
            if q > 0.0: b, m = _pick1(lo, dl, fx, fy, np.log(max(df[y, x], 0.05)), 4); a += (b-a)*q
            o[y, x] = a
    return o
@nb.njit(cache=True, fastmath=True, parallel=True)
def _up(lo, dl, dh, x0, y0, H, W, s, C, cv, df):
    """半分辨率烟雾按深度相近度放大后叠到画面（预乘 over）；轮廓上的像素按覆盖比例把「前面」「后面」两份混起来"""
    h, w, _ = lo.shape
    for y in nb.prange(H):
        fy = (y+0.5)/s-0.5-y0
        if fy < -1 or fy > h: continue
        for x in range(W):
            fx = (x+0.5)/s-0.5-x0
            if fx < -1 or fx > w: continue
            d = np.log(max(dh[y, x], 0.05)); r, g, b, a, m = _pick(lo, dl, fx, fy, x0, y0, d, 1); q = cv[y, x]
            if m > 0.08: r, g, b, a, m = _pick(lo, dl, fx, fy, x0, y0, d, 2)      # 紧挨着的四个样本全是另一层的：往外多找一圈，不然轮廓外面会留一道没有火光的方块边
            if m > 0.08: r, g, b, a, m = _pick(lo, dl, fx, fy, x0, y0, d, 3)
            if q > 0.0:
                r2, g2, b2, a2, m = _pick(lo, dl, fx, fy, x0, y0, np.log(max(df[y, x], 0.05)), 3); r += (r2-r)*q; g += (g2-g)*q; b += (b2-b)*q; a += (a2-a)*q
            k = 1-a; C[y, x, 0] = C[y, x, 0]*k+r; C[y, x, 1] = C[y, x, 1]*k+g; C[y, x, 2] = C[y, x, 2]*k+b

@nb.njit(cache=True, fastmath=True, parallel=True)
def _haze(C, dist, ro, right, up, fwd, tanx, tany, beta, hs, z0, hz, th0, sun, scol, g, amb, warm):
    H, W, _ = C.shape; n = hz.shape[0]
    for y in nb.prange(H):
        v = (1-(y+0.5)/H*2)*tany
        for x in range(W):
            u = ((x+0.5)/W*2-1)*tanx; dx = fwd[0]+right[0]*u+up[0]*v; dy = fwd[1]+right[1]*u+up[1]*v; dz = fwd[2]+right[2]*u+up[2]*v; l = 1/np.sqrt(dx*dx+dy*dy+dz*dz); dx *= l; dy *= l; dz *= l
            d = dist[y, x]; d = 30000.0 if d > 11700 else d; k = dz/hs; t = d if abs(k*d) < 1e-3 else (1-np.exp(-min(max(k*d, -30.0), 30.0)))/k; tau = beta*np.exp(-min(max((ro[2]-z0)/hs, -3.0), 30.0))*t; T = np.exp(-min(max(tau, 0.0), 30.0))
            a = (0.5-(np.arctan2(dy, dx)+th0)/6.2831853)%1.0*n; i = int(a) % n; f = a-int(a); j = (i+1) % n; c = dx*sun[0]+dy*sun[1]+dz*sun[2]; ph = (1-g*g)/(1+g*g-2*g*c)**1.5*0.25
            for q in range(3): s = (hz[i, q]*(1-f)+hz[j, q]*f)*amb+warm[q]+scol[q]*ph; C[y, x, q] = C[y, x, q]*T+s*(1-T)

@nb.njit(cache=True, fastmath=True)
def _lines(C, dist, P, A, rgb, w, inten, D, H, W, mode):
    """抗锯齿线段（高斯截面）。mode 0：加色发光；1：遮挡（小石块、沙粒）"""
    for n in range(P.shape[0]):
        x0, y0, x1, y1 = P[n]; r = w[n]; R = 2.6*r+1; dx = x1-x0; dy = y1-y0; L2 = dx*dx+dy*dy+1e-6
        X0 = max(0, int(min(x0, x1)-R)); X1 = min(W-1, int(max(x0, x1)+R)); Y0 = max(0, int(min(y0, y1)-R)); Y1 = min(H-1, int(max(y0, y1)+R))
        if (X1-X0) > 2600 or X1 < X0 or Y1 < Y0: continue
        for y in range(Y0, Y1+1):
            for x in range(X0, X1+1):
                if dist[y, x] < D[n]: continue
                t = ((x+0.5-x0)*dx+(y+0.5-y0)*dy)/L2; t = 0.0 if t < 0 else (1.0 if t > 1 else t); q = ((x+0.5-x0-t*dx)**2+(y+0.5-y0-t*dy)**2)/(r*r)
                if q > 6.8: continue
                k = np.exp(-q)*inten[n]*(A[n, 0]*(1-t)+A[n, 1]*t)
                if mode == 0:
                    for c in range(3): C[y, x, c] += k*rgb[n, c]
                else:
                    k = min(k, 1.0)
                    for c in range(3): C[y, x, c] = C[y, x, c]*(1-k)+k*rgb[n, c]

@nb.njit(cache=True, fastmath=True)
def _ribbon(A, dist, P, D, w, a, H, W):
    """折线的覆盖率：每个像素只取最浓的那一段，接缝处不会叠成一串点"""
    for n in range(P.shape[0]-1):
        x0, y0 = P[n]; x1, y1 = P[n+1]; R = 2.6*max(w[n], w[n+1])+1; dx = x1-x0; dy = y1-y0; L2 = dx*dx+dy*dy+1e-6
        if not (np.isfinite(x0) and np.isfinite(x1)): continue
        X0 = max(0, int(min(x0, x1)-R)); X1 = min(W-1, int(max(x0, x1)+R)); Y0 = max(0, int(min(y0, y1)-R)); Y1 = min(H-1, int(max(y0, y1)+R))
        for y in range(Y0, Y1+1):
            for x in range(X0, X1+1):
                if dist[y, x] < D[n]: continue
                t = ((x+0.5-x0)*dx+(y+0.5-y0)*dy)/L2; t = 0.0 if t < 0 else (1.0 if t > 1 else t); r = w[n]*(1-t)+w[n+1]*t; q = ((x+0.5-x0-t*dx)**2+(y+0.5-y0-t*dy)**2)/(r*r)
                if q > 6.8: continue
                k = np.exp(-q)*(a[n]*(1-t)+a[n+1]*t)
                if k > A[y, x]: A[y, x] = k
def ribbon(c, P, width, alpha, rgb, blur=0.0):
    """一条柔和的带子（翼尖涡、凝结尾迹）：宽度（米）和浓度沿线变化"""
    P = np.asarray(P, float); p, d = c.px(P); k = max(c.k, 0.5); w = np.broadcast_to(np.asarray(width, float), (len(P),))/d/c.tx*0.5*c.W; w2 = np.maximum(w, 0.75*k); a = np.broadcast_to(np.asarray(alpha, float), (len(P),))*w/w2; A = np.zeros((c.H, c.W), np.float32); _ribbon(A, c.distV, p, d-0.3, w2, a, c.H, c.W)
    if blur*k > 0.4: A = cv2.GaussianBlur(A, (0, 0), blur*k)
    c.C = c.C*(1-A[..., None])+A[..., None]*np.array(rgb, np.float32)

_nz = np.random.RandomState(3).rand(256, 256).astype(np.float32); _nz = cv2.GaussianBlur(np.tile(_nz, (3, 3)), (0, 0), 1.0)[256:512, 256:512]; _nz = (_nz-_nz.min())/(_nz.max()-_nz.min())
def noise2(x, y): return cv2.remap(_nz, ((x*1.0) % 256).astype(np.float32), ((y*1.0) % 256).astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_WRAP)

def euler(yaw): c, s = math.cos(yaw), math.sin(yaw); return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1.0]])
def tankR(M):
    """fluid.py 里坦克朝 +x；换到车体矩阵（车头 +Y）"""
    M = np.asarray(M)[:3, :3]; return M@np.array([[0, -1, 0], [1, 0, 0], [0, 0, 1.0]])
def dirR(d):
    """让模拟的 +x 对准世界方向 d（保持 z 向上）"""
    d = np.asarray(d, float); d = d/np.linalg.norm(d); y = np.cross([0, 0, 1.0], d); y /= np.linalg.norm(y); return np.stack([d, y, np.cross(d, y)], 1)

_cache = {}
def sim(name, *k):
    if (name, k) not in _cache: _cache[(name, k)] = V.SimVol(f"{F}/sim/{name}", *k)
    return _cache[(name, k)]
def ge():
    if "ge" not in _cache: _cache["ge"] = V.Explosion(f"{F}/assets/vdb/ge_np")
    return _cache["ge"]

class Ctx:
    """一帧的合成环境"""
    def __init__(s, C, dist, m, sky, sun_e, sun_c, t, W, H):
        M = np.array(m["cam"]); s.C = C; s.dist = dist; s.m = m; s.t = t; s.W, s.H = W, H; s.ro = M[:3, 3].copy(); s.right = M[:3, 0].copy(); s.up = M[:3, 1].copy(); s.fwd = -M[:3, 2].copy(); s.tx = m["tanx"]; s.ty = m["tany"]; s.sun = np.array(m["sun"], float); K = SKY[sky]; s.K = K
        s.cam = dict(ro=s.ro, right=s.right, up=s.up, fwd=s.fwd, tanx=s.tx, tany=s.ty); s.sun_rgb = np.array(sun_c)*sun_e*0.30; s.sky_rgb = np.array(K["avg"])*np.array([0.82, 0.78, 0.70])+np.array([0.05, 0.034, 0.018])*sun_e*0.42; s.th0 = K["th"]-math.atan2(s.sun[1], s.sun[0]); s.q = []; s.post = []; s.k = W/1920.0
        el = rad(K["el"]); az = math.atan2(s.sun[1], s.sun[0]); s.sunv = np.array([math.cos(el)*math.cos(az), math.cos(el)*math.sin(az), math.sin(el)])     # 画面里看得见的太阳（天空图里的高度）
        X, Y = np.meshgrid((np.arange(W, dtype=np.float32)+0.5)/W*2-1, 1-(np.arange(H, dtype=np.float32)+0.5)/H*2); s.X, s.Y = X, Y; s.half = 2 if W > 1000 and not FINE[0] else 1; s.S = (dist > 0.975*MF).astype(np.float32); s.dl = cv2.erode(dist, np.ones((3, 3), np.uint8))[::s.half, ::s.half] if s.half > 1 else dist; s.world = None; s.raw = RAW if RAW is not None and RAW.shape == dist.shape else dist/MF; s.edge = EDGE if EDGE is not None and EDGE[0].shape == dist.shape else (np.zeros((H, W), np.float32), dist.astype(np.float32))
    def flying(s, pos, R):
        """天上被运动模糊抹开的飞机：这一圈里每个像素都是「几成飞机、几成天」（距离那一层是八次采样的平均，正好能反推出来）。pos 世界坐标，R 米"""
        p, d = s.px([pos])
        if not np.isfinite(p[0, 0]): return
        q = R/d[0]/s.tx*0.5*s.W; r = np.sqrt(((s.X*0.5+0.5)*s.W-p[0, 0])**2+((0.5-s.Y*0.5)*s.H-p[0, 1])**2); k = r < q
        if k.sum() < 20 or (s.raw[k] > 0.97).mean() < 0.35: return      # 还在沙脊后面、贴着地的不算
        n = d[0]/MF; k &= (s.raw > n*0.75) & (s.raw < 0.985); c = np.clip((cv2.GaussianBlur(s.raw, (0, 0), 0.8)-n)/(1-n), 0, 1); s.edge = (np.where(k, c, s.edge[0]).astype(np.float32), np.where(k, MF, s.edge[1]).astype(np.float32)); s.dist = np.where(k, d[0], s.dist).astype(np.float32); s.S = np.where(k, c, s.S).astype(np.float32); s.dl = cv2.erode(s.dist, np.ones((3, 3), np.uint8))[::s.half, ::s.half] if s.half > 1 else s.dist
    def fineedge(s, M, Z, R=None):
        """单张大图的轮廓：M 是一个像素里几十次采样的平均距离，Z 是单次打中的真距离。5×5 里最近的 Z 是前面那样东西、最远的 M 是后面，平均落在哪儿就是几成——天线这种两三个像素粗的也算得准"""
        Z = Z*np.sqrt(1+(s.X*s.tx)**2+(s.Y*s.ty)**2)      # Z 是沿镜头轴的深度，M 是沿视线的距离：先换成一样的，不然画面两侧全被当成轮廓
        if R is not None and R.any():      # 灌木的叶子是半透明贴片，平均距离那一层在这里不可信：用单次打中的那层，几成按周围一小片里打中的比例算
            K7 = np.ones((9, 9), np.uint8); n_ = cv2.erode(Z.astype(np.float32), K7); g_ = cv2.dilate(Z.astype(np.float32), K7); w_ = cv2.GaussianBlur(np.clip((Z-n_)/np.maximum(g_-n_, 1e-3), 0, 1).astype(np.float32), (0, 0), 1.4); M = np.where(R, n_+(g_-n_)*w_, M).astype(np.float32); Z = np.where(R, n_, Z)
        K = np.ones((5, 5), np.uint8); N = cv2.erode(np.minimum(Z, M).astype(np.float32), K); G = cv2.dilate(M.astype(np.float32), K); k = G > N*1.06+0.4; q = np.where(k, np.clip((M-N)/np.maximum(G-N, 1e-3), 0, 1), 0).astype(np.float32); q = np.where(q < 0.02, 0, q).astype(np.float32)
        s.edge = (q, np.where(k, G, M).astype(np.float32)); s.dist = np.where(k, N, M).astype(np.float32); s.dl = s.dist; s.raw = (M/MF).astype(np.float32); s.zr = Z.astype(np.float32); s.S = np.where(G > 0.975*MF, np.where(k, q, 1.0), 0).astype(np.float32)
    def thin(s, pos, R, tk=1.0):
        """飞机周围（单张大图用）：桨叶、机翼的虚影和轮廓，每个像素是「几成飞机、几成后面」。平均距离那一层是几十次采样混出来的，正好能反推；四周全是天的，后面就是天；贴着地飞的，竖着、横着各做一次闭运算把细东西抹平，就是后面地面的距离"""
        p, d = s.px([pos])
        if not np.isfinite(p[0, 0]): return
        d0 = float(d[0]); f = 1/d0/s.tx*0.5*s.W; x0, x1 = int(max(0, p[0, 0]-R*f)), int(min(s.W, p[0, 0]+R*f)); y0, y1 = int(max(0, p[0, 1]-R*f)), int(min(s.H, p[0, 1]+R*f))
        if x1-x0 < 20 or y1-y0 < 20: return
        z = (slice(y0, y1), slice(x0, x1)); M = s.raw[z]*MF; e = d0+max(R*1.1, 0.15*d0); rim = np.concatenate([M[0], M[-1], M[:, 0], M[:, -1]]); rim = rim[rim > e]
        if len(rim) and (rim > 0.985*MF).mean() > 0.93: G = np.full_like(M, MF)
        else: n = int(tk*f) | 1; b = cv2.copyMakeBorder(M, n, n, n, n, cv2.BORDER_REPLICATE); G = np.maximum(*[cv2.morphologyEx(b, cv2.MORPH_CLOSE, np.ones(q, np.uint8))[n:-n, n:-n] for q in ((n, 1), (1, n))])
        k = (M > e) & (G > e); a = np.where(k, np.clip((G-M)/np.maximum(G-d0, 1.0), 0, 1), 0).astype(np.float32); k &= a > 0.004
        n = np.full_like(M, d0); Zr = getattr(s, "zr", None)
        if Zr is not None:      # 桨、断下来的零件各有各的远近：虚影里零星打中的那几下就是它的真距离，在附近抹匀
            h = (Zr[z] < e+R).astype(np.float32); v = np.where(h > 0, Zr[z], 0).astype(np.float32); u, t = np.zeros_like(h), np.zeros_like(h)
            for sg, wt in ((6.0, 1.0), (16.0, 1e-2), (45.0, 1e-4)): u += wt*cv2.GaussianBlur(h, (0, 0), sg); t += wt*cv2.GaussianBlur(v, (0, 0), sg)      # 近处打中的说了算，近处没有再看远一点的，过渡是连着的
            n = np.where(u > 1e-9, t/np.maximum(u, 1e-9), d0)
        s.edge[0][z] = np.where(k, 1-a, s.edge[0][z]); s.edge[1][z] = np.where(k, G, s.edge[1][z]); s.dist[z] = np.where(k, n, s.dist[z]); s.S[z] = np.where(k & (G > 0.975*MF), 1-a, s.S[z]).astype(np.float32)
    def see(s, f, z=Ellipsis):
        """按距离判断看不看得见（f 给一张距离图、返回 0～1）；轮廓上、被运动模糊抹开的地方，「前面」「后面」按比例混"""
        q = s.edge[0][z]; a = f(s.dist[z]); return a if not q.any() else (1-q)*a+q*f(s.edge[1][z])
    @property
    def distV(s): return np.where(s.edge[0] > 0.5, s.edge[1], s.dist).astype(np.float32)
    def coc(s, D):
        """弥散圆直径（像素）"""
        N = s.m.get("fstop"); f = s.m["lens"]/1000
        if not N: return 0.0
        S = max(s.m["focus"], 0.2); return f*f/(N*(S-f))*np.abs(D-S)/np.maximum(D, 0.05)*s.m["lens"]/1000/f/(s.m["tanx"]*2*s.m["lens"]/1000)*s.W
    def px(s, P):
        """世界坐标 → 像素 + 距离（镜头后面的给 nan）"""
        P = np.atleast_2d(np.asarray(P, float)); v = P-s.ro; z = v@s.fwd; ok = z > 0.05; zz = np.where(ok, z, 1.0); x = ((v@s.right)/zz/s.tx*0.5+0.5)*s.W; y = (0.5-(v@s.up)/zz/s.ty*0.5)*s.H; x = np.where(ok, x, np.nan); return np.stack([x, y], 1), np.linalg.norm(v, axis=1)
    def vol(s, v, pos, R, sig, alb, alb2=None, fire=0.0, shadow=0.75, step=0.9, glow=0.0, g=0.45, light=1.0, colors=None, bias=0.0):
        if v is None: return
        q = dict(v=v, pos=np.asarray(pos, float), R=R, sig=sig, alb=alb, alb2=alb2, fire=fire, shadow=shadow, step=step, glow=glow, g=g, light=light, colors=colors, bias=bias); s.lod(q, s.dl.shape[1]); q["v"] = V.trim(q["v"])
        if q["v"] is not None: s.q.append(q)
    def explosion(s, fr, pos, size, yaw=0.0, sig=0.9, alb=(0.40, 0.31, 0.22), fire=1.0, shadow=0.75, light=1.0, glow=0.0, cool=1.0, base=0.75, **k):
        if fr < 0 or fr > 188: return
        z = max(float((np.asarray(pos, float)-s.ro)@s.fwd)-size, 4.0); k_ = size/170.0/z/s.tx*0.5*s.W/s.half; pl = 4 if k_ < 0.34 else 2 if k_ < 0.70 else 1      # 远处的爆炸直接读并过的体素
        s.vol(V._expl(ge().at(fr, pl), size, cool=cool, base=base, pl=pl), pos, euler(yaw), sig*14.0/size, alb, fire=fire, shadow=shadow, light=light, glow=glow, **k)
    def lod(s, q, w):
        """远处的烟：一个体素还不到一个像素，就先并成大一号的体素（光照格子能快十几倍，画面看不出差别）"""
        v = q["v"]; d = v["d"]; n = np.array(d.shape[::-1])*v["h"]; P = np.array([[x, y, z] for x in (0, n[0]) for y in (0, n[1]) for z in (0, n[2])])+np.asarray(v["lo"], float); R = q["R"]; R = np.asarray(R, float) if np.ndim(R) == 2 else euler(R); P = q["pos"]+P@R.T; z = (P-s.ro)@s.fwd
        if z.min() < 20: return
        k = v["h"]/z.min()/s.tx*0.5*w; f = 4 if k < 0.36 else 2 if k < 0.72 else 1
        if f == 1 or min(d.shape) < f*6: return
        q["v"] = dict(v, d=V.pool(d, f), f=V.pool(v.get("f"), f), m=V.pool(v.get("m"), f), h=v["h"]*f)
    def refine(s, q):
        """单张大图：一个体素占好几个像素的，拆成一半大小，再用噪声把边缘和内部扯出模拟分辨率以下的细丝"""
        v = q["v"]; z = max(float((V.center(v, q["pos"], q["R"])-s.ro)@s.fwd), 2.0); px = v["h"]/z/s.tx*0.5*s.W; n = v["d"].size; k = 1 if px < 1.3 else 2 if px < 6 else 3 if px < 20 else 4
        while k > 1 and n*k**3 > (60e6 if q["fire"] > 0 or px < 6 else 12e6): k -= 1      # 扬尘本来就软，拆一半够了（直升机吹起来的有三十团，全拆细要七八分钟）
        if px > 55: q["fire"] = 0.0      # 给远景准备的烟柱凑得这么近：烟还行，火只剩一团糊
        if px < 0.9: return
        a = float(np.clip((px-0.9)/2.5, 0, 1))*(1.7 if px > 20 else 1.0); sd = float(np.sum(np.abs(q["pos"])) % 29)+1.3; o = {b: None if v.get(b) is None else V.detail(v[b].astype(np.float32), k, 1.5*a, 0.75*min(a, 1.0), sd) for b in ("d", "f")}; q["v"] = dict(v, d=o["d"], f=o["f"], m=None if v.get("m") is None else V.detail(v["m"].astype(np.float32), k, 0.0, 0.0, sd), h=v["h"]/k); q["step"] = q["step"]*(1.0 if k == 1 else 1.25)
    def run_vols(s, haze):
        dl = s.dl; h, w = dl.shape
        if any(q["shadow"] > 0 for q in s.q):
            d = s.fwd+(s.X[::s.half, ::s.half]*s.tx)[..., None]*s.right+(s.Y[::s.half, ::s.half]*s.ty)[..., None]*s.up; d /= np.linalg.norm(d, axis=-1, keepdims=True); P = s.ro+d*dl[..., None]; sh = np.ones((h, w), np.float32)
            for q in s.q:
                if q["shadow"] > 0: a = V.shadow(s.cam, dl, q["v"], q["pos"], q["R"], s.sun, q["sig"], P); sh *= 1-q["shadow"]*(1-a)
            if FINE[0] and (s.edge[0] > 0.02).any():      # 轮廓外那两三个像素：影子按后面的地面再算一遍，不然车外面一圈亮边
                k = s.edge[0] > 0.02; e = np.where(k, s.edge[0], 0).astype(np.float32); dd = np.where(k, s.edge[1], 20000).astype(np.float32); P = s.ro+d*dd[..., None]; s2 = np.ones((h, w), np.float32)
                for q in s.q:
                    if q["shadow"] > 0: a = V.shadow(s.cam, dd, q["v"], q["pos"], q["R"], s.sun, q["sig"], P); s2 *= 1-q["shadow"]*(1-a)
                sh = sh*(1-e)+s2*e; del s2, dd
            del P, d
            if s.half > 1: sh = _upsh(sh.astype(np.float32), dl.astype(np.float32), s.dist, float(s.half), *s.edge)
            s.C *= sh[..., None]
        e = np.where(s.edge[1] < 0.975*MF, s.edge[0], 0)[..., None] if FINE[0] else None
        if e is not None and e.any(): B = s.C.copy(); haze(s.C, s.dist); haze(B, s.edge[1]); s.C = (s.C*(1-e)+B*e).astype(np.float32); del B, e
        else: haze(s.C, s.dist)
        o = []
        for q in s.q:
            if FINE[0]: q = dict(q); s.refine(q)      # 临到画才拆细，画完就扔：几十团一起拆细能吃掉十几 GB
            r = V.render(s.cam, dl, q["v"], q["pos"], q["R"], s.sun, s.sun_rgb*q["light"], s.sky_rgb*(0.5+0.5*q["light"]), alb=q["alb"], alb2=q["alb2"], sig=q["sig"], fire=q["fire"], step=q["step"], glow=q["glow"], g=q["g"], colors=q["colors"], seed=int(s.t*24))
            if r is None: continue
            if FINE[0]:      # 单张大图：轮廓、桨叶虚影那些像素，按「后面」的距离再算一遍，和「前面」的按比例混
                x0, y0, x1, y1 = r[1]; z = (slice(y0, y1), slice(x0, x1)); e = s.edge[0][z]
                if (e > 0.02).any():
                    dd = np.zeros_like(dl); dd[z] = np.where(e > 0.02, s.edge[1][z], 0); r2 = V.render(s.cam, dd, q["v"], q["pos"], q["R"], s.sun, s.sun_rgb*q["light"], s.sky_rgb*(0.5+0.5*q["light"]), alb=q["alb"], alb2=q["alb2"], sig=q["sig"], fire=q["fire"], step=q["step"], glow=q["glow"], g=q["g"], colors=q["colors"], seed=int(s.t*24))
                    if r2 is not None and r2[1] == r[1]: e = np.where(e > 0.02, e, 0)[..., None]; r = (r[0]*(1-e)+r2[0]*e, r[1])
            a, (x0, y0, x1, y1) = r; c = V.center(q["v"], q["pos"], q["R"]); D = float(np.linalg.norm(c-s.ro)); o.append((D+q["bias"], a, x0, y0, D))
        for _, a, x0, y0, D in sorted(o, key=lambda z: -z[0]):
            # 远处的烟同样要过一层雾
            rgb = a[..., :3].astype(np.float32); al = a[..., 3:].astype(np.float32); hh, ww = al.shape[:2]; k = s.half; white = np.ones((1, 1, 3), np.float32)
            b = s.coc(D)/k*0.33
            if b > 0.8:
                q = int(b*2.5)+1; X0, Y0, X1, Y1 = max(0, x0-q), max(0, y0-q), min(w, x0+ww+q), min(h, y0+hh+q); a = cv2.copyMakeBorder(a.astype(np.float32), y0-Y0, Y1-y0-hh, x0-X0, X1-x0-ww, cv2.BORDER_CONSTANT, value=(0, 0, 0, 0)); a = cv2.GaussianBlur(a, (0, 0), b); x0, y0 = X0, Y0; hh, ww = a.shape[:2]; rgb = a[..., :3]; al = a[..., 3:]
            T, I = s.haze_at(D, (x0+ww/2)*k, (y0+hh/2)*k); a[..., :3] = rgb*T+I*al
            if FINE[0] and s.half == 1: h1, w1 = min(hh, s.H-y0), min(ww, s.W-x0); s.C[y0:y0+h1, x0:x0+w1] = s.C[y0:y0+h1, x0:x0+w1]*(1-a[:h1, :w1, 3:])+a[:h1, :w1, :3]; continue
            _up(a.astype(np.float32), dl.astype(np.float32), s.dist, x0, y0, s.H, s.W, float(s.half), s.C, *s.edge)
    def haze_at(s, D, x, y):
        c = np.zeros((1, 1, 3), np.float32); u = (x/s.W*2-1)*s.tx; v = (1-y/s.H*2)*s.ty; f = s.fwd+s.right*u+s.up*v; b = np.ones((1, 1, 3), np.float32)
        for a in (c, b): _haze(a, np.array([[D]], np.float32), s.ro, s.right, s.up, f/np.linalg.norm(f), 1e-6, 1e-6, *s.hz_args)
        return b-c, c
    def lines(s, P0, P1, rgb, width, inten=1.0, fade=(1.0, 1.0), mode=0, bias=0.0, minw=0.55):
        """世界坐标线段；width 是米"""
        P0 = np.atleast_2d(P0); P1 = np.atleast_2d(P1); a, da = s.px(P0); b, db = s.px(P1); ok = np.isfinite(a[:, 0]) & np.isfinite(b[:, 0]); n = len(P0)
        if not ok.any(): return
        w = np.broadcast_to(np.asarray(width, float), (n,))/np.minimum(da, db)/s.tx*0.5*s.W; bl = 0.30*np.nan_to_num(np.asarray(s.coc(np.minimum(da, db)), float))+np.zeros(n); w0 = np.maximum(w, 1e-3); w = np.sqrt(w*w+bl*bl); I = np.broadcast_to(np.asarray(inten, float), (n,))*(w0/w)**(1.0 if mode else 1.5)*np.minimum(1, w/(minw*max(s.k, 0.5))); w = np.maximum(w, minw*max(s.k, 0.5)); C = np.broadcast_to(np.asarray(rgb, float), (n, 3)); A = np.broadcast_to(np.asarray(fade, float), (n, 2))
        _lines(s.C, s.distV, np.concatenate([a, b], 1)[ok], A[ok].astype(np.float64), C[ok].astype(np.float64), w[ok], I[ok].astype(np.float64), (np.minimum(da, db)-0.15+bias)[ok], s.H, s.W, mode)

FINE = [0]      # 1：出单张大图（still.py）。火花画细、烟火多算一层细节；片子里不开——每帧花样不同会闪，也慢
@nb.njit(cache=True, fastmath=True)
def _polys(C, dist, X, Y, D, rgb, w, I, T, H, W):
    """火花：一粒一条弯折线，尾巴细、暗、红，头上粗、亮、白；每个像素只取最近的一段，接头处不会亮成一串珠子"""
    n, m = X.shape
    for i in range(n):
        R = 2.4*w[i]+1; X0 = max(0, int(X[i].min()-R)); X1 = min(W-1, int(X[i].max()+R)); Y0 = max(0, int(Y[i].min()-R)); Y1 = min(H-1, int(Y[i].max()+R))
        if X1 < X0 or Y1 < Y0 or X1-X0 > 3000: continue
        for y in range(Y0, Y1+1):
            for x in range(X0, X1+1):
                if dist[y, x] < D[i]: continue
                b = 1e9; u = 0.0
                for j in range(m-1):
                    dx = X[i, j+1]-X[i, j]; dy = Y[i, j+1]-Y[i, j]; t = ((x+0.5-X[i, j])*dx+(y+0.5-Y[i, j])*dy)/(dx*dx+dy*dy+1e-6); t = 0.0 if t < 0 else (1.0 if t > 1 else t); q = (x+0.5-X[i, j]-t*dx)**2+(y+0.5-Y[i, j]-t*dy)**2
                    if q < b: b = q; u = (j+t)/(m-1)
                r = max(w[i]*(0.45+0.55*u), 0.60); q = b/(r*r)
                if q > 5.8: continue
                k = np.exp(-q)*I[i]*(0.05+0.95*u*u**0.35)*min(1.0, w[i]*(0.45+0.55*u)/0.60); h = T[i]*(0.40+0.60*u)
                C[y, x, 0] += k*rgb[0]; C[y, x, 1] += k*rgb[1]*(0.16+0.84*h); C[y, x, 2] += k*rgb[2]*(0.03+0.97*h*h)
def fineline(c, Q, wd, I, T, rgb):
    """Q：一串时刻的位置（从尾到头，每个是 n×3），wd 米，I 亮度，T 还有多热（0～1）"""
    a = [c.px(q) for q in Q]; X = np.stack([z[0][:, 0] for z in a], 1); Y = np.stack([z[0][:, 1] for z in a], 1); D = a[-1][1]; g = np.isfinite(X).all(1) & np.isfinite(Y).all(1) & (D > 0.6)
    if not g.any(): return
    p = wd/D/c.tx*0.5*c.W; p = np.where(p > 1.1*c.k, 1.1*c.k+(p-1.1*c.k)*0.12, p); bl = 0.30*np.asarray(c.coc(D), float)+np.zeros(len(D)); q = np.sqrt(p*p+bl*bl); I = I*np.minimum(p/np.maximum(q, 1e-6), 1)**1.5; _polys(c.C, c.distV, X[g].astype(np.float64), Y[g].astype(np.float64), (D-0.15)[g], np.array(rgb, float), q[g].astype(np.float64), I[g].astype(np.float64), np.asarray(T, float)[g], c.H, c.W)
def forks(c, Q, z, r, wd, I, T, rgb):
    """亮的那几粒飞到一半炸开的小叉（钢屑里的碳烧爆了）"""
    if len(z): a, _ = c.px(Q[0][z]); b, _ = c.px(Q[-1][z]); z = z[(np.nan_to_num(np.linalg.norm(a-b, axis=1)) > 34*c.k) & (T[z] > 0.5)]      # 飞得快、还烫着的才炸叉；慢悠悠往下掉的画了叉像小箭头
    if not len(z): return
    z = np.repeat(z, 6); h = Q[-1][z]; g = (Q[-1]-Q[-2])[z]; sp = np.linalg.norm(g, axis=1, keepdims=True); d = r.randn(len(z), 3); d = g*0.7+d/np.linalg.norm(d, axis=1, keepdims=True)*sp*1.1; ln = (0.6+2.2*r.rand(len(z)))[:, None]; fineline(c, [h+d*ln*j/3.0 for j in range(4)], wd[z]*0.55, I[z]*0.55, T[z], rgb)
def finesparks(c, P, t, L, v, r, n, col, w, inten, shut, floor):
    """真火花：曝光长一点、拉得长，绝大多数又细又暗，只有少数几粒亮得发白"""
    m = 9; f = np.clip(1-t/L, 0, 1); ok = f > 0.02; br = 0.05+2.6*r.rand(n)**5+0.5*r.rand(n)**2; ex = np.minimum(shut*(0.7+1.5*r.rand(n)), t); wd = w*(0.14+0.30*r.rand(n)**2+0.16*(br > 1.2)); Q = [P(t-ex*(1-j/(m-1.0))) for j in range(m)]
    if floor is not None: Q = [np.concatenate([q[:, :2], np.maximum(q[:, 2:], floor)], 1) for q in Q]
    I = inten*br*f**0.6; T = f**0.8*np.minimum(1, 0.55+0.45*br); fineline(c, [q[ok] for q in Q], wd[ok], I[ok], T[ok], col); forks(c, Q, np.where(ok & (br > 0.9) & (r.rand(n) < 0.12))[0], r, wd, I, T, col)
def sparks(c, t0, pos, n, vmin, vmax, life=0.7, dirv=None, spread=1.0, seed=0, col=(9, 4.2, 1.3), w=0.012, grav=9.8, drag=1.2, inten=1.0, shut=0.5/FPS, floor=None):
    """弹道火花：初速随机，空气阻力 + 重力，按快门拉线"""
    t = c.t-t0
    if t < 0 or t > life*1.6: return
    if FINE[0]: n = int(n*2.4)
    r = np.random.RandomState(seed); v = r.randn(n, 3)
    if dirv is not None: d = np.asarray(dirv, float); d /= np.linalg.norm(d); v = v*spread+d*1.6
    v /= np.linalg.norm(v, axis=1, keepdims=True); v *= (vmin+(vmax-vmin)*r.rand(n)**2)[:, None]; L = life*(0.35+1.1*r.rand(n)); dg = drag*(0.6+r.rand(n))
    def P(q): k = ((1-np.exp(-dg*q))/dg)[:, None]; p = np.asarray(pos)+v*k; p[:, 2] -= 0.5*grav*q*q; return p
    if FINE[0]: c.fine = getattr(c, "fine", []); c.fine.append(lambda: finesparks(c, P, t, L, v, r, n, col, w, inten, shut, floor)); return
    a, b = P(max(t-shut, 0)), P(t)
    if floor is not None: a[:, 2] = np.maximum(a[:, 2], floor); b[:, 2] = np.maximum(b[:, 2], floor)
    f = np.clip(1-t/L, 0, 1)**0.7; ok = f > 0; br = 0.25+1.5*r.rand(n)**2.2; C = np.array(col)*np.stack([np.ones(n), 0.35+0.65*f, 0.2+0.8*f*f], 1); c.lines(a[ok], b[ok], C[ok], w*(0.5+0.8*r.rand(n)**2)[ok], (inten*f*br)[ok], fade=(0.06, 1.0))
def chunks(c, t0, pos, n, vmin, vmax, life=2.2, seed=0, col=(0.10, 0.075, 0.05), w=0.06, up=1.0, floor=None, spread=1.0):
    """飞溅的沙石块（遮挡，不发光）：大多很碎，少数几块大的；每块拆成两三段，不会是一根整齐的棍"""
    t = c.t-t0
    if t < 0 or t > life: return
    r = np.random.RandomState(seed); v = r.randn(n, 3)*spread; v[:, 2] = np.abs(v[:, 2])+up; v /= np.linalg.norm(v, axis=1, keepdims=True); v *= (vmin+(vmax-vmin)*r.rand(n)**1.6)[:, None]; sz = w*(0.16+1.5*r.rand(n)**5); dg = 0.35+0.03/np.maximum(sz, 0.006)
    def P(q): k = ((1-np.exp(-dg*q))/dg)[:, None]; p = np.asarray(pos)+v*k; p[:, 2] -= 4.9*q*q/(1+0.25*dg*q); return p
    fl = pos[2]-0.6 if floor is None else floor; g = np.array(col)*(0.6+0.8*r.rand(n))[:, None]; m = 3; off = r.randn(m, n, 3)*0.55
    for i in range(m):
        q1 = max(t-0.5/FPS*0.8*i/m, 0); q0 = max(q1-0.5/FPS*0.34, 0); o = off[i]*sz[:, None]; a, b = P(q0)+o, P(q1)+o; ok = b[:, 2] > fl; c.lines(a[ok], b[ok], g[ok], (sz*(1-0.22*i))[ok], 0.72*float(ss(t, 0.03, 0.11)), mode=1)
def tracer(c, p0, p1, u, L=9.0, col=(7, 3.4, 1.0), w=0.07, inten=1.6):
    """炮弹曳光：u 是弹头走过的比例，L 是拖尾长度（米）"""
    if u < 0 or u > 1.15: return
    p0, p1 = np.asarray(p0, float), np.asarray(p1, float); D = np.linalg.norm(p1-p0); d = (p1-p0)/D; h = min(u, 1)*D; q = max(0, h-L)
    if u > 1: q = min(D, (u-1)*D+D-L); 
    if h > q: c.lines([p0+d*q], [p0+d*h], col, w*2.4, inten*0.30, fade=(0.0, 1.0)); c.lines([p0+d*q], [p0+d*h], (col[0]*1.5, col[1]*1.9, col[2]*2.4), w, inten, fade=(0.05, 1.0))
def puffs(c, pts, age, r0, grow, col, a0, life, seed=0, soft=0.6):
    """一串软烟团（火箭弹尾烟）：pts N×3、age N；按深度柔和相交，带噪声细节和朝阳面明暗"""
    p, d = c.px(pts); o = np.argsort(-d); H, W = c.H, c.W; sl = np.array([c.sun@c.right, c.sun@c.up])
    for i in o:
        if not np.isfinite(p[i, 0]) or age[i] < 0 or age[i] > life: continue
        R = (r0+grow*(1-math.exp(-age[i]*2.2))); q = R/d[i]/c.tx*0.5*W
        if q < 0.7: continue
        x0, x1, y0, y1 = int(max(0, p[i, 0]-q*1.3)), int(min(W, p[i, 0]+q*1.3+1)), int(max(0, p[i, 1]-q*1.3)), int(min(H, p[i, 1]+q*1.3+1))
        if x1 <= x0 or y1 <= y0: continue
        X, Y = np.meshgrid((np.arange(x0, x1)+0.5-p[i, 0])/q, (p[i, 1]-np.arange(y0, y1)-0.5)/q); X = X.astype(np.float32); Y = Y.astype(np.float32); s_ = seed+i*7.3; n = 0.6*noise2(X*7+s_*3.1, Y*7+s_*5.7+age[i]*3)+0.4*noise2(X*17+s_*9.1, Y*17-age[i]*5+s_); r2 = np.sqrt(X*X+Y*Y); a = ss(1.05-r2+(n-0.5)*0.95, 0.0, 0.75)*a0*(1-age[i]/life)**0.8*c.see(lambda D: np.clip((D-d[i])/(R*soft)+0.5, 0, 1), (slice(y0, y1), slice(x0, x1)))
        lit = np.clip(0.55+0.45*(X*sl[0]+Y*sl[1])+(n-0.5)*0.6, 0.12, 1.2)[..., None]; T, I = c.haze_at(d[i], p[i, 0], p[i, 1]); rgb = np.array(col)*(c.sun_rgb*1.25*lit+c.sky_rgb)*T+I; C = c.C[y0:y1, x0:x1]; C *= 1-a[..., None]; C += (rgb*a[..., None]).astype(np.float32)
def glowball(c, pos, R, col, inten):
    """瞬间强光（炮口、起爆）：圆形辉光，交给光晕去扩散；挡在前面的东西按深浅慢慢露出来（一刀切的话车身像拼贴）"""
    p, d = c.px([pos])
    if not np.isfinite(p[0, 0]): return
    q = R/d[0]/c.tx*0.5*c.W; r2 = ((c.X*0.5+0.5)*c.W-p[0, 0])**2+((0.5-c.Y*0.5)*c.H-p[0, 1])**2; c.C += (np.exp(-r2/(q*q))*c.see(lambda D: ss(D, d[0]-1.5*R-0.3, d[0]+0.35*R).astype(np.float32))*inten)[..., None]*np.array(col, np.float32)

def sundisc(c, inten=260.0, size=0.30, col=(1, 0.86, 0.62), aur=0.0, th=3.0, acol=(1, 0.62, 0.28)):
    """太阳圆盘；aur 是圆盘四周的日晕（近处亮、几度之内衰减）"""
    p, _ = c.px([c.ro+c.sunv*1000])
    if not np.isfinite(p[0, 0]): return
    if aur > 0: dg = np.sqrt(((c.X*0.5+0.5)*c.W-p[0, 0])**2+((0.5-c.Y*0.5)*c.H-p[0, 1])**2)*(c.tx*2/c.W)*180/math.pi; c.C += ((np.exp(-dg/th)+0.8*np.exp(-dg/(th*0.28)))*aur*c.S)[..., None].astype(np.float32)*np.array(acol, np.float32)
    r = size*math.pi/180/c.tx*0.5*c.W; d = np.sqrt(((c.X*0.5+0.5)*c.W-p[0, 0])**2+((0.5-c.Y*0.5)*c.H-p[0, 1])**2); c.C += (ss(d, r*1.25, r*0.8)*c.S*inten)[..., None].astype(np.float32)*np.array(col, np.float32)
def rays(c, C, k=0.10, n=48, ln=0.75):
    """体积光：从太阳方向做径向模糊"""
    p, _ = c.px([c.ro+c.sunv*1000])
    if not np.isfinite(p[0, 0]): return C
    s = 4; im = cv2.resize(np.minimum(C, 9)*(c.dist > 0.75*MF)[..., None].astype(np.float32), (c.W//s, c.H//s), interpolation=cv2.INTER_AREA); cx, cy = p[0]/s; cx = np.clip(cx, -c.W, 2*c.W/s); a = np.zeros_like(im); w = 0
    for i in range(n): z = 1-ln*i/n; M = np.float32([[z, 0, cx*(1-z)], [0, z, cy*(1-z)]]); g = 0.965**i; a += cv2.warpAffine(im, np.linalg.inv(np.vstack([M, [0, 0, 1]]))[:2].astype(np.float32), (im.shape[1], im.shape[0]), flags=cv2.INTER_LINEAR | cv2.WARP_INVERSE_MAP)*0 if False else cv2.warpAffine(im, M, (im.shape[1], im.shape[0]), flags=cv2.INTER_LINEAR)*g; w += g
    return C+cv2.resize(cv2.GaussianBlur(a/w, (0, 0), 2), (c.W, c.H))*k
def bloom(C, k=1.0, w=0.075, streak=0.02):
    s = k; hi = np.minimum(C, 220.0); o = np.zeros_like(C); H, W = C.shape[:2]
    for i, (sg, a) in enumerate(((2.2, 0.30), (7, 0.26), (22, 0.20), (64, 0.14), (170, 0.10))):
        q = max(1, int(sg*s/3)); q = min(q, 32); d = cv2.resize(hi, (max(2, W//q), max(2, H//q)), interpolation=cv2.INTER_AREA) if q > 1 else hi; d = cv2.GaussianBlur(d, (0, 0), max(0.6, sg*s/q)); o += a*(cv2.resize(d, (W, H), interpolation=cv2.INTER_CUBIC) if q > 1 else d)
    C = C*(1-w)+np.maximum(o, 0)*w
    if streak > 0:
        b = np.maximum(hi-7.0, 0); 
        if b.max() > 0: d = cv2.resize(b, (W//8, H//2), interpolation=cv2.INTER_AREA); d = cv2.GaussianBlur(d, (0, 0), sigmaX=46*s, sigmaY=0.7); C = C+cv2.resize(d, (W, H))*np.array([0.45, 0.62, 1.0], np.float32)*streak*8
    return C
def shimmer(c, C, mask, amp=1.6, f=1.0, sp=1.0):
    """热浪：向上飘的扰动"""
    H, W = c.H, c.W; y, x = np.mgrid[0:H, 0:W].astype(np.float32); k = c.k; a = noise2(x/k*0.045*f+3, (y/k*0.09*f+c.t*34*sp))-0.5; b = noise2(x/k*0.10*f+71, (y/k*0.17*f+c.t*61*sp))-0.5; d = (a+0.6*b)*2*amp*k*mask; e = (noise2(x/k*0.05*f+31, y/k*0.10*f+c.t*40*sp)-0.5)*2*amp*0.8*k*mask; return cv2.remap(C, x+d.astype(np.float32), y+e.astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
def finish(c, C, ex, gain=(1, 1, 1), sat=1.22, power=1.16, off=0.0, split=0.5, vig=0.30, grain=0.016, ca=0.0005, seed=0):
    H, W = C.shape[:2]; C = np.maximum(C, 0)*ex*np.array(gain, np.float32)
    if vig: C = C*(1-vig*ss(np.sqrt((c.X*0.92)**2+(c.Y*0.62)**2), 0.45, 1.35))[..., None]
    y = agx(C.astype(np.float32), sat, power, off); l = (y@np.array([0.3, 0.59, 0.11], np.float32))[..., None]; y = y+split*((1-l)**2*np.array([-0.012, 0.004, 0.020], np.float32)+l*l*np.array([0.016, 0.004, -0.018], np.float32))
    if ca:
        for ch, z in ((0, 1+ca), (2, 1-ca)): y[..., ch] = cv2.warpAffine(y[..., ch], np.float32([[z, 0, W/2*(1-z)], [0, z, H/2*(1-z)]]), (W, H), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
    if grain: r = np.random.RandomState(seed); g = cv2.GaussianBlur(r.randn(H, W).astype(np.float32), (0, 0), 0.55)[..., None]*1.6+0.3*r.randn(H, W, 3).astype(np.float32); y = y+g*grain*(0.35+1.1*np.sqrt(np.clip(l*(1-l)*4, 0, 1)))
    return np.clip(y, 0, 1)
