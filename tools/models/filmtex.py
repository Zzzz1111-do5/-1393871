"""把微电影的材质（tools/film/nodes.py 的 paint / air_paint / glass）烘成贴图，套在游戏原来的模型上。
模型一个面都不减，块名、块的位置都不变，只换贴图坐标：每辆车一张图集（颜色 / 法线 / 粗糙度 / 金属度）。

  python tools/models/filmtex.py veh/ztz99a2 air/j20_v6 …      写 $FILMTEX/<kind>_<key>/{model.glb, c.png, n.png, r.png, m.png}
  选项：size=2048  图集边长

每一步：
  1 读 GLB，按「会一起动的一组」焊点、重算法线（折角 34°，和微电影一样）
  2 拆成一片片（朝向相近、连在一起的面），看得见的地方多给像素，看不见的少给，排进图集；一样的车轮共用一份
  3 图集上每个像素反查模型上的位置、法线、原贴图坐标
  4 照微电影的公式算颜色（底色 + 色差 + 竖向污渍 + 掉漆的棱边 + 积灰）、粗糙度、金属度、法线，再乘上环境光遮蔽
依赖：numpy scipy numba opencv-python embreex"""
import json, os, re, struct, sys, time
import numpy as np, numba as nb, cv2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vehskin
from embed import Tex, meta, vec, load_glb, glb_of, used, Rays, cosdirs, weld, fnormal, corner_normals, _find, sstep, srgb2lin, lin2srgb, rotY, lab, comps
OUT = os.environ.get("FILMTEX", "/tmp/filmtex"); S = 1 / 2.8

# ---------------------------------------------------------------- 噪声：和 Blender 的 Noise Texture 同一个算法，花纹跟微电影里一样
@nb.njit(cache=True, inline="always")
def _rot(x, k): return nb.uint32((nb.uint32(x) << nb.uint32(k)) | (nb.uint32(x) >> nb.uint32(32 - k)))
@nb.njit(cache=True)
def _hash3(kx, ky, kz):
    a = b = c = nb.uint32(0xdeadbeef + (3 << 2) + 13); c = nb.uint32(c + nb.uint32(kz)); b = nb.uint32(b + nb.uint32(ky)); a = nb.uint32(a + nb.uint32(kx))
    c ^= b; c = nb.uint32(c - _rot(b, 14)); a ^= c; a = nb.uint32(a - _rot(c, 11)); b ^= a; b = nb.uint32(b - _rot(a, 25)); c ^= b; c = nb.uint32(c - _rot(b, 16)); a ^= c; a = nb.uint32(a - _rot(c, 4)); b ^= a; b = nb.uint32(b - _rot(a, 14)); c ^= b; c = nb.uint32(c - _rot(b, 24)); return c
@nb.njit(cache=True)
def _grad(h, x, y, z):
    h &= 15; u = x if h < 8 else y; vt = x if (h == 12 or h == 14) else z; v = y if h < 4 else vt; return (-u if h & 1 else u) + (-v if h & 2 else v)
@nb.njit(cache=True)
def _perlin(x, y, z):
    X = np.floor(x); Y = np.floor(y); Z = np.floor(z); fx = x - X; fy = y - Y; fz = z - Z; X = nb.int64(X); Y = nb.int64(Y); Z = nb.int64(Z); u = fx * fx * fx * (fx * (fx * 6 - 15) + 10); v = fy * fy * fy * (fy * (fy * 6 - 15) + 10); w = fz * fz * fz * (fz * (fz * 6 - 15) + 10); r = 0.0
    for k in range(2):
        for j in range(2):
            for i in range(2): r += (u if i else 1 - u) * (v if j else 1 - v) * (w if k else 1 - w) * _grad(_hash3((X + i) & 0xFFFFFFFF, (Y + j) & 0xFFFFFFFF, (Z + k) & 0xFFFFFFFF), fx - i, fy - j, fz - k)
    return 0.982 * r
@nb.njit(cache=True)
def _fbm(x, y, z, det, rough):
    s = 0.0; a = 1.0; m = 0.0; f = 1.0; n = int(det)
    for i in range(n + 1): s += _perlin(f * x, f * y, f * z) * a; m += a; a *= rough; f *= 2.0
    r = det - n
    if r > 0: s2 = s + _perlin(f * x, f * y, f * z) * a; return (1 - r) * (0.5 * s / m + 0.5) + r * (0.5 * s2 / (m + a) + 0.5)
    return 0.5 * s / m + 0.5
@nb.njit(cache=True, parallel=True)
def _noise(P, sx, sy, sz, det, rough, dist):
    out = np.empty(len(P), np.float32)
    for i in nb.prange(len(P)):
        x = P[i, 0] * sx; y = P[i, 1] * sy; z = P[i, 2] * sz
        if dist: a = _perlin(x + 137.1, y + 211.3, z + 163.7) * dist; b = _perlin(x + 91.7, y + 251.9, z + 119.3) * dist; c = _perlin(x + 181.1, y + 73.3, z + 233.9) * dist; x += a; y += b; z += c
        out[i] = _fbm(x, y, z, det, rough)
    return out
def noise(P, scale, det=3, rough=0.55, dist=0.0): s = (scale,) * 3 if np.isscalar(scale) else scale; return _noise(P, float(s[0]), float(s[1]), float(s[2]), float(det), rough, dist)
vehskin.noise = noise
def ss(x, lo, hi, a=0.0, b=1.0): t = np.clip((x - lo) / (hi - lo), 0, 1); return a + (b - a) * (t * t * (3 - 2 * t))
def mix(f, a, b): f = f[:, None] if getattr(f, "ndim", 0) == 1 else f; return a + (np.asarray(b, np.float32) - a) * f

# ---------------------------------------------------------------- 拆片
@nb.njit(cache=True)
def _charts(order, F3, N, A, ns, nb_, cosc, cs, cf):
    """从大面开始，沿共用的边一圈一圈往外长：和起点朝向差不到 cosc 的归一片；cs / cf：每个面和哪些面投影会叠在一起，叠在一起的不进同一片"""
    n = len(N); lab = np.full(n, -1, np.int64); st = np.empty(n, np.int64); c = 0
    for s in order:
        if lab[s] >= 0: continue
        lab[s] = c; st[0] = s; h = 0; m = 1; nx, ny, nz = N[s, 0], N[s, 1], N[s, 2]
        while h < m:
            f = st[h]; h += 1
            for k in range(ns[f], ns[f + 1]):
                g = nb_[k]
                if lab[g] < 0 and N[g, 0] * nx + N[g, 1] * ny + N[g, 2] * nz > cosc:
                    ok = True
                    for j in range(cs[g], cs[g + 1]):
                        if lab[cf[j]] == c: ok = False; break
                    if ok: lab[g] = c; st[m] = g; m += 1
        c += 1
    return lab, c
def charts(P, N, A, cf=None, tol=0.004, deg=48):
    W, i = weld(P.reshape(-1, 3), tol); F = i.reshape(-1, 3); n = len(F); E = np.stack([F, F[:, [1, 2, 0]]], -1).reshape(-1, 2); k = np.sort(E, 1); hk = k[:, 0] * len(W) + k[:, 1]; f = np.repeat(np.arange(n), 3); o = np.argsort(hk, kind="stable"); hk = hk[o]; f = f[o]; b = np.concatenate([[True], hk[1:] != hk[:-1]]); g = np.cumsum(b) - 1; cnt = np.bincount(g); fst = np.where(b)[0]; a = []; c = []
    for d in range(1, 4): m = np.where(np.arange(len(hk)) + d < fst[g] + cnt[g])[0]; a += [f[m], f[m + d]]; c += [f[m + d], f[m]]
    a = np.concatenate(a); c = np.concatenate(c); o = np.argsort(a, kind="stable"); ns = np.zeros(n + 1, np.int64); np.add.at(ns, a + 1, 1); cf = np.zeros((0, 2), np.int64) if cf is None else cf[np.argsort(cf[:, 0], kind="stable")]; cs = np.zeros(n + 1, np.int64); np.add.at(cs, cf[:, 0] + 1, 1); return _charts(np.argsort(-A), F, N, A, np.cumsum(ns), c[o], float(np.cos(np.radians(deg))), np.cumsum(cs), cf[:, 1].copy())
@nb.njit(cache=True)
def _skyline(wh, W, H):
    """矩形排进 W×H：从左下往上堆；放不下返回 False"""
    n = len(wh); pos = np.zeros((n, 2), np.int64); X = np.zeros(4 * W + 8, np.int64); Y = np.zeros(4 * W + 8, np.int64); m = 1; X[1] = W
    for i in range(n):
        w, h = wh[i]; by = 1 << 60; bx = 0; bi = -1; waste = 1 << 60
        for k in range(m):
            x = X[k]
            if x + w > W: break
            y = 0; j = k; ws = 0
            while j < m and X[j] < x + w: y = max(y, Y[j]); j += 1
            if y + h > H: continue
            j = k
            while j < m and X[j] < x + w: e = X[j + 1] if j + 1 < m else W; ws += (min(e, x + w) - max(X[j], x)) * (y - Y[j]); j += 1
            if y + h < by or (y + h == by and ws < waste): by = y + h; bx = x; bi = k; waste = ws
        if bi < 0: return False, pos
        pos[i, 0] = bx; pos[i, 1] = by - h; e = bx + w; j = bi
        while j < m and X[j] < e: j += 1
        ly = Y[j - 1]; le = X[j] if j < m else W; ins = 2 if le > e else 1; d = ins - (j - bi)
        if d > 0:
            for k in range(m - 1, j - 1, -1): X[k + d] = X[k]; Y[k + d] = Y[k]
        elif d < 0:
            for k in range(j, m): X[k + d] = X[k]; Y[k + d] = Y[k]
        m += d; X[bi] = bx; Y[bi] = by
        if ins == 2: X[bi + 1] = e; Y[bi + 1] = ly
    return True, pos

# ---------------------------------------------------------------- 图集光栅化
@nb.njit(cache=True)
def _raster(T, H, W, ids):
    """T：每个三角形三个角的像素坐标；每个像素记下三角形号和重心坐标，像素中心在三角形外一点点也算（边上不留缝）"""
    I = np.full((H, W), -1, np.int32); B = np.zeros((H, W, 2), np.float32); D = np.full((H, W), 1e9, np.float32)
    for t in range(len(T)):
        x0, y0 = T[t, 0]; x1, y1 = T[t, 1]; x2, y2 = T[t, 2]; d = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
        if abs(d) < 1e-9:
            x, y = int(x0), int(y0)
            if 0 <= x < W and 0 <= y < H and I[y, x] < 0: I[y, x] = ids[t]; D[y, x] = 5.0; B[y, x, 0] = B[y, x, 1] = 0.333
            continue
        a0 = max(int(min(x0, x1, x2) - 1), 0); a1 = min(int(max(x0, x1, x2) + 1), W - 1); b0 = max(int(min(y0, y1, y2) - 1), 0); b1 = min(int(max(y0, y1, y2) + 1), H - 1); l0 = max(((x2 - x1) ** 2 + (y2 - y1) ** 2) ** 0.5, 1e-9) / abs(d); l1 = max(((x0 - x2) ** 2 + (y0 - y2) ** 2) ** 0.5, 1e-9) / abs(d); l2 = max(((x1 - x0) ** 2 + (y1 - y0) ** 2) ** 0.5, 1e-9) / abs(d)
        for y in range(b0, b1 + 1):
            for x in range(a0, a1 + 1):
                px = x + 0.5; py = y + 0.5; v = ((px - x0) * (y2 - y0) - (x2 - x0) * (py - y0)) / d; w = ((x1 - x0) * (py - y0) - (px - x0) * (y1 - y0)) / d; u = 1 - v - w; e = max(-u / l0, -v / l1, -w / l2, 0.0)      # 在外面几个像素
                if e > 1.0 or e >= D[y, x]: continue
                u = max(u, 0.0); v = max(v, 0.0); w = max(w, 0.0); s = u + v + w; D[y, x] = e; I[y, x] = ids[t]; B[y, x, 0] = v / s; B[y, x, 1] = w / s
    return I, B
@nb.njit(cache=True)
def _rects(P2, ch, nc, R):
    """每片试 18 个角度，取外框面积最小的；返回角度号、左下角、宽高"""
    lo = np.full((nc, len(R), 2), 1e18); hi = -lo
    for t in range(len(P2)):
        c = ch[t]
        for k in range(3):
            for a in range(len(R)):
                x = P2[t, k, 0] * R[a, 0] + P2[t, k, 1] * R[a, 1]; y = -P2[t, k, 0] * R[a, 1] + P2[t, k, 1] * R[a, 0]
                if x < lo[c, a, 0]: lo[c, a, 0] = x
                if x > hi[c, a, 0]: hi[c, a, 0] = x
                if y < lo[c, a, 1]: lo[c, a, 1] = y
                if y > hi[c, a, 1]: hi[c, a, 1] = y
    A = np.zeros(nc, np.int64); L = np.zeros((nc, 2)); W = np.zeros((nc, 2))
    for c in range(nc):
        b = 1e30
        for a in range(len(R)):
            w = hi[c, a, 0] - lo[c, a, 0]; h = hi[c, a, 1] - lo[c, a, 1]; q = (w + 0.01) * (h + 0.01) * (1.0 if a == 0 else 1.03)
            if q < b: b = q; A[c] = a; L[c] = lo[c, a]; W[c, 0] = w; W[c, 1] = h
    return A, L, W
@nb.njit(cache=True)
def _lines(D, I, S2, ids):
    """把一条条线段画进图里（记线段号），给距离变换当起点"""
    H, W = D.shape
    for i in range(len(S2)):
        x0, y0, x1, y1 = S2[i]; n = int(max(abs(x1 - x0), abs(y1 - y0)) * 1.5) + 1
        for k in range(n + 1): x = int(x0 + (x1 - x0) * k / n); y = int(y0 + (y1 - y0) * k / n); x = min(max(x, 0), W - 1); y = min(max(y, 0), H - 1); D[y, x] = 0; I[y, x] = ids[i]
def pack(area_wh, w, size, pad, last=0):
    """每片宽高（米）× 权重 → 同一个比例尺能塞进 size² 的最大值；last：最后一格固定这么大（放看不见的面）"""
    def fit(s):
        q = np.minimum(np.ceil(area_wh * (w * s)[:, None]), size - 2 * pad - 2).astype(np.int64) + 1 + 2 * pad
        if last: q[-1] = last
        o = np.lexsort((-q[:, 0], -q[:, 1])); ok, p = _skyline(q[o], size, size); r = np.empty_like(p); r[o] = p; return ok, r, q
    lo, hi = 1.0, 4000.0; best = None
    for _ in range(16):
        m = (lo * hi) ** 0.5; ok, p, q = fit(m)
        if ok: lo = m; best = (m, p, q)
        else: hi = m
        if hi / lo < 1.004: break
    return best

# ---------------------------------------------------------------- 贴图放大：原图小，直接放大会糊
def crisp(a, up, k=7):
    """色块迷彩：聚类成几种颜色再按概率放大（边缘干净）；不是色块的图用三次插值。a：线性 RGB"""
    h, w = a.shape[:2]; big = cv2.resize(a, (w * up, h * up), interpolation=cv2.INTER_CUBIC)
    if h * w > 4096 * 4096 // up ** 2: return np.maximum(big, 0)
    L = lab(cv2.bilateralFilter(a.astype(np.float32), 5, 0.12, 2)); X = L.reshape(-1, 3); rng = np.random.default_rng(1); q = X[rng.choice(len(X), min(len(X), 60000), replace=False)].astype(np.float32); cv2.setRNGSeed(3); _, _, c = cv2.kmeans(q, k, None, (3, 40, 0.05), 3, cv2.KMEANS_PP_CENTERS)
    l = np.concatenate([((x[:, None] - c[None]) ** 2).sum(-1).argmin(1) for x in np.array_split(X, max(1, len(X) // 200000))]); r = np.linalg.norm(X - c[l], axis=1)
    if np.percentile(r, 85) > 7: return np.maximum(big, 0)
    lb = l.reshape(h, w); P = np.stack([cv2.GaussianBlur(cv2.resize((lb == i).astype(np.float32), (w * up, h * up), interpolation=cv2.INTER_CUBIC), (0, 0), up * 0.35) for i in range(k)], -1); ix = P.argmax(-1); m = np.stack([a.reshape(-1, 3)[l == i].mean(0) if (l == i).any() else np.zeros(3) for i in range(k)]).astype(np.float32); o = m[ix]
    lo = cv2.resize(cv2.GaussianBlur(a - m[lb], (0, 0), 1.0), (w * up, h * up), interpolation=cv2.INTER_CUBIC); return np.maximum(cv2.GaussianBlur(o, (0, 0), 0.6) + lo * 0.6, 0)
def sample(a, uv):
    """线性插值取色（贴图可以平铺）"""
    h, w = a.shape[:2]; return remap(a, (uv[:, 0] % 1) * w - 0.5, (uv[:, 1] % 1) * h - 0.5, borderMode=cv2.BORDER_WRAP)

# ---------------------------------------------------------------- 漆面公式（系数和 tools/film/nodes.py 一样）
DUST = np.array([0.50, 0.342, 0.178], np.float32)      # 和游戏里的沙地一个色相（微电影是 0.47 0.325 0.195，那边的太阳更暖）
TONE = dict(veh=(1.24, np.array([0.985, 1.015, 0.92], np.float32)), heli=(1.2, np.array([1.12, 1.15, 1.05], np.float32)), jet=(1.1, np.array([1.2, 1.2, 1.17], np.float32)))      # 游戏里的环境光偏紫、调色又减了饱和度：贴图先补回来，看上去才和微电影一样绿
def paint(col, O, Nz, h, bev, ao, rough=0.74, metal=0.0, dust=0.64, wear=0.65, flat=None, grime=0.5, sat=0.9, low=None, soft=False, mud=0.0, soot=None):
    """col 底色（线性）、O 物体坐标（米，z 朝上）、h 离地高度、bev 离棱边多近 0..1 → 颜色、粗糙度、金属度、起伏"""
    n1 = noise(O, 1.7, 4, 0.6); n2 = noise(O, 34, 4, 0.65); n3 = noise(O, 7.5, 5, 0.62, 0.4); g = col @ np.array([0.2126, 0.7152, 0.0722], np.float32); c = g[:, None] + (col - g[:, None]) * sat; c = c * ss(n1, 0.3, 0.7, 0.86, 1.1)[:, None]
    if grime: st = noise(O, (9.0, 9.0, 0.7), 3, 0.6); c = mix(ss(st, 0.52, 0.75) * 0.45 * grime, c, (0.045, 0.038, 0.03))
    m = np.zeros(len(c), np.float32)
    if wear: m = ss(bev, 0.25, 0.8) * ss(n2, 0.46, 0.60) * wear; c = mix(m, c, (0.16, 0.14, 0.12))
    up = ss(Nz, 0.35, 0.95)
    kk = np.clip((g + 0.035) / 0.115, 0.42, 1) if soft else 1.0      # 深色漆上同样一层沙看着重得多：越黑落得越薄，迷彩的深色块才留得住
    d = np.maximum(ss(h, 1.25, 0.15), 0 if low is None else low * (0.5 + 0.5 * kk)) * 0.80 + up * 0.42 * kk if flat is None else up * 0.35 + flat
    d = d + (1 - ao) * 0.25 * kk * (Nz > -0.5); d = d * ss(n3, 0.28, 0.68, 0.45, 1.25) * dust; d = np.minimum(d + ss(n2, 0.45, 0.8) * 0.10 * kk * dust, 0.94); c = mix(d, c, mix(ss(n2, 0.3, 0.7), DUST * 0.86, DUST * 1.1)); r = d * (0.96 - rough) + ss(n3, 0.3, 0.7, rough - 0.08, rough + 0.07); z = n2 * 0.5 + d * 0.4
    if mud:      # 甩上去的泥：越靠下越多，结成块，往上只剩一点点泥点；朝上的平面攒得厚
        lw = ss(h, 1.15, 0.22); a_ = noise(O, 9.5, 5, 0.68, 0.5); b_ = noise(O, 62, 3, 0.6); th = 0.70 - 0.24 * lw - 0.05 * up * lw; md = ss(a_, th, th + 0.05) * lw; dr = ss(b_, 0.735 - 0.05 * lw, 0.765 - 0.05 * lw) * ss(h, 1.7, 0.7); q_ = np.clip(np.maximum(md * ss(b_, 0.2, 0.55, 0.55, 1.0), dr * 0.9) * mud, 0, 0.93); c = mix(q_, c, np.array([0.150, 0.100, 0.056], np.float32) * ss(n3, 0.3, 0.7, 0.75, 1.25)[:, None]); r = r + (0.95 - r) * q_; m = m * (1 - q_); z = z + q_ * 0.9
    if soot is not None: c = mix(soot * ss(n3, 0.2, 0.6, 0.55, 1.0), c, (0.016, 0.015, 0.014)); r = np.maximum(r, 0.8 * soot)
    return c, r, m * 0.6 + metal, z
def air_paint(col, O, bev, ao, rough=0.42, metal=0.15, line=0.6, px=0.01):
    """飞机漆面：分块色差 + 面板缝 + 油污；px 每个像素几米（缝比像素细就按比例淡掉）"""
    x, y, z = O.T; u = y; v = np.abs(x) + z * 0.9; row = np.floor(v / 0.62); u2 = u - (row % 2) * 0.5 * 1.25; cx = np.floor(u2 / 1.25); fu = (u2 / 1.25 - cx) * 1.25; fv = (v / 0.62 - row) * 0.62; e = np.minimum(np.minimum(fu, 1.25 - fu), np.minimum(fv, 0.62 - fv)); w = 0.006; g = np.clip((w * 0.5 + px * 0.5 - e) / px, 0, 1) * np.minimum(1.0, w / px + 0.35)
    t = (np.sin(row * 12.9898 + cx * 78.233) * 43758.5453) % 1; c = col * mix(np.full(len(col), line, np.float32), np.ones(3), (0.93 + 0.11 * t)[:, None] * np.ones(3)); c = mix(g * line * 0.75, c, c * 0.35); n = noise(O, 0.9, 5, 0.65); n2 = noise(O, (6.0, 0.5, 6.0), 4, 0.6); c = mix(ss(n2, 0.5, 0.8) * 0.28, c, col * 0.55); c = c * ss(n, 0.3, 0.7, 0.88, 1.08)[:, None]; m = ss(bev, 0.3, 0.9) * ss(noise(O, 30, 3, 0.6), 0.5, 0.65) * 0.35; c = mix(m, c, (0.30, 0.30, 0.30)); return c, ss(n, 0.3, 0.7, rough - 0.07, rough + 0.08) + g * 0.2, np.full(len(c), metal, np.float32) + m * 0.5, -g
RX = dict(glass=re.compile(r"glass|glsaa|lens|optic|window|mirror|visor|canopy|Color_J13|Corrogated_Shiny", re.I), light=re.compile(r"light(?!_?gr[ae]y)|lamp", re.I), rubber=re.compile(r"rubber|tire|tyre", re.I), track=re.compile(r"track|chain|gusen", re.I), metal=re.compile(r"chrome|steel|barrel|noz|exhaust", re.I))
CAR = dict(ztz99a2=[(r"sdsd", dict(rough=0.78, dust=0.62, wear=0.75)), (r"Type-99tank", dict(rgb=(0.075, 0.085, 0.045), rough=0.78, dust=0.6)), (r"133009", dict(rgb=(0.05, 0.055, 0.035), rough=0.6, dust=0.65)), (r"A07", dict(rgb=(0.36, 0.014, 0.010), rough=0.45, dust=0.30, wear=0.2)), (r"D0", dict(rgb=(0.62, 0.36, 0.045), rough=0.45, dust=0.30, wear=0.2))],
           t90m=[(r".", dict(rough=0.68, dust=0.70, wear=0.6))],
           # F-16 的风挡和机身同一张贴图：按位置（|x|、最低 y、z 前后）加深浅认
           # 座舱盖：这些原模型是实心的浅色塑料，换成深色玻璃（座舱盖那几块里只有这种材质是玻璃，别的是边框）
           f15=[(r"PaletteMaterial003", dict(glass="Body"))], a10_v4=[(r"AlternateRWing", dict(glass="Body"))], f16_v3=[(r"Material\.001$", dict(glass="Body", box=(1.15, 6.3, -12.1, -9.3), dark=0.151))], f35_v4=[(r"Whitish_grey", dict(glass="Canopy"))], j10m_v2=[(r"PaletteMaterial002", dict(glass="Canopy"))], j11m_v2=[(r"PaletteMaterial002", dict(glass="Canopy"))], su35m_v2=[(r"PaletteMaterial002", dict(glass="Canopy"))], j16m_v2=[(r"PaletteMaterial002", dict(glass="Canopy"))],
           j6m_v2=[(r"PaletteMaterial003", dict(glass="Canopy"))], j8m_v2=[(r"PaletteMaterial003", dict(glass="Canopy"))], mig29m_v2=[(r"PaletteMaterial002", dict(glass="Canopy"))], su57m_v2=[(r"PaletteMaterial002", dict(glass="Canopy"))],
           b2_v4=[(r"material_2|White", dict(rgb=(0.085, 0.088, 0.086), front=-12.0))])      # 原模型这两种材质是纯白的：机头那几块是风挡，其余是后缘舵面
SAME = dict(gj11=("x47b_v4", (118, 124, 130)), gj2=("mq9_v5", (178, 182, 184)), z20=("uh60", (100, 110, 104)))      # 借外形换涂装的：只出贴图，网格用原来那份
WHEEL = dict(ztz99a2=[(r"Color_007", dict(rgb=(0.022, 0.021, 0.02), dust=0.95, flat=0.42, wear=0)), (r".", dict(rgb=(0.085, 0.10, 0.055), rough=0.78, dust=0.95, flat=0.50, wear=0.8, grime=1.0))])
GUNQ = dict(ztz99a2=0.62, t90m=0.62, m26=0.14, pz4h=0.14, t72b3=0.16, t64=0.22)      # 炮管、炮盾落沙：片子里的两种车最重，其余一律 0.36；M26 车身是深橄榄色，重了会像换了根炮管
TYRE = {"brdm2", "fk2000", "hmmwv", "jltv", "nasams", "pantsir", "patriot", "stryker", "zbl08g", "type87rcv2", "cram", "t625"}      # 轮式车：轮胎上的沙薄一点，看得出是黑胶皮
WR = {}
STEELRIM = {"kv1"}      # 全钢的负重轮，没有挂胶
def tyres(P, gid, gu, key):
    """每个面是不是负重轮（1）、主动轮 / 诱导轮（2）；顺便量每个轮的轴和半径（WR）"""
    R = np.zeros((len(gu), 3)); k = np.zeros(len(gu), np.int8); L = []
    for i, x in enumerate(gu):
        if not re.match(r"^W\d", x): continue
        v = P[gid == i].reshape(-1, 3); lo, hi = v.min(0), v.max(0); R[i] = [(lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2, max(hi[1] - lo[1], hi[2] - lo[2]) / 2]; L.append((i, lo[1], R[i, 2]))
    WR[key] = R
    if key not in TYRE and L:
        y0 = min(y for _, y, _ in L); big = np.median([r for _, y, r in L if y < y0 + 0.25])
        for i, y, r in L: k[i] = 1 if y < y0 + 0.25 and r > big * 0.8 else 2
    return k[gid]
def own_mat(tab, key, name):
    for r, d in tab.get(key, []):
        if re.search(r, name): return dict(d)
    return {}
def cls(name):
    for k in ("glass", "light", "rubber", "track", "metal"):
        if RX[k].search(name): return k
    return "paint"

# ---------------------------------------------------------------- 读模型
def gather(kind, key, log):
    info = meta(kind)["m"][key]; blk, mats = load_glb(glb_of(kind, key)); pre = ("V_" if kind == "veh" else "A_") + key + "__"; rep = set(); glow = set(info.get("glow") or {}); B = []
    for p in info["parts"].values(): rep |= set((p.get("rep") or {}).values())
    for full, prims in blk.items():
        if not full.startswith(pre): continue
        nm = full[len(pre):]; p = info["parts"].get(nm)
        if p is None: log("元数据里没有这块，跳过：" + nm); continue
        if nm in rep or p.get("old"): continue      # 已经被切开过的新块顶替
        a = p.get("a"); k = p.get("k"); tex = not (k in ("cav", "int", "glass") or (a is not None and a < 0.97) or nm in glow)
        for r in prims: B.append(dict(name=full, nm=nm, g=p["g"], k=k, tex=tex, glow=nm in glow, a=a, mat=r["mat"], P=r["P"][r["F"]], UV=r["UV"][r["F"]], met=p.get("met")))
    return info, B, mats, pre
def edges(P): return np.stack([np.linalg.norm(P[:, (i + 1) % 3] - P[:, i], axis=1) for i in range(3)], 1)
def share(P, lab, M, vis, own, keep, log, what):
    """一样的零件（整个车轮、一节节履带板）共用贴图：lab 零件号（-1 = 不管）；每种留看得最清楚的 keep 个当正主，其余照三角形顺序对上"""
    ix = np.where(lab >= 0)[0]; ix = ix[np.argsort(lab[ix], kind="stable")]; l = lab[ix]; st = np.concatenate([[0], np.where(np.diff(l))[0] + 1, [len(l)]]); E = edges(P); cls_ = []; n = 0; fam = {}
    for i in range(len(st) - 1): j = ix[st[i]:st[i + 1]]; e = E[j]; fam.setdefault((len(j), round(float(e.sum()) / 0.05 / max(len(j), 1) ** 0.5)), []).append((j, e))
    for (c, q), v in sorted(fam.items()):
        for j, e in v:
            for k in cls_:
                if len(k[0][1]) == c and np.abs(k[0][1] - e).max() < 0.02 and (M[k[0][0]] == M[j]).all(): k.append((j, e)); break
            else: cls_.append([(j, e)])
    for k in cls_:
        o = sorted(range(len(k)), key=lambda i: -vis[k[i][0]].mean()); top = o[:keep]; n += len(top)
        for r, i in enumerate(o): own[k[i][0]] = own[k[top[r % len(top)]][0]] if r >= len(top) else k[i][0]
    log(f"{what} {len(st) - 1} 个，{len(cls_)} 种，单独画 {n} 个"); return own
def patches(P):
    """顺着「绕向一致」的公共边把三角形连成片（同一片里的面朝向是一致的）"""
    from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
    W, i = weld(P.reshape(-1, 3), 0.0008); F = i.reshape(-1, 3).astype(np.int64); N = len(W); e = np.stack([F, F[:, [1, 2, 0]]], -1).reshape(-1, 2); a = e[:, 0] * N + e[:, 1]; b = e[:, 1] * N + e[:, 0]; t = np.repeat(np.arange(len(F)), 3); o = np.argsort(a); j = np.minimum(np.searchsorted(a[o], b), len(a) - 1); ok = a[o][j] == b; return connected_components(coo_matrix((np.ones(ok.sum()), (t[ok], t[o][j][ok])), shape=(len(F), len(F))), directed=False)
PERM = np.array([[0, 1, 2], [1, 2, 0], [2, 0, 1], [0, 2, 1], [2, 1, 0], [1, 0, 2]])
def share_wheels(P, n, g, M, vis, own, cor, log):
    """一样的车轮（可能镜像、面的顺序不同）按位置对上：正主只留看得最清楚的那个"""
    from scipy.spatial import cKDTree
    W = []; k = 0; ws = [x for x in sorted(set(g)) if re.match(r"^W\d", x)]
    for w in ws: ix = np.where(g == w)[0]; q = P[ix].reshape(-1, 3); W.append((ix, P[ix] - (q.min(0) + q.max(0)) / 2, float(vis[ix].mean())))
    ref = []
    for ix, Q, _ in sorted(W, key=lambda x: -x[2]):
        best = None
        for ix0, Q0, T0 in ref:
            if abs(len(Q0) - len(Q)) > 0.03 * len(Q) or np.abs(np.ptp(Q.reshape(-1, 3), 0) - np.ptp(Q0.reshape(-1, 3), 0)).max() > 0.06: continue
            for t in ((1, 1, 1), (-1, 1, 1), (-1, 1, -1), (1, 1, -1)):
                t = np.array(t, float); c = Q.mean(1) * t; _, j = T0.query(np.concatenate([c, n[ix] * t * 0.1], 1)); d = np.stack([np.abs(Q * t - Q0[j][:, p]).max((1, 2)) for p in PERM], 1); m = d.argmin(1); ok = d.min(1) < 0.04
                if best is None or ok.mean() > best[0]: best = (ok.mean(), ok, ix0[j], m)
        if best and best[0] > 0.9: o = best[1]; own[ix[o]] = own[best[2][o]]; cor[ix[o]] = PERM[best[3][o]]; k += 1
        else: ref.append((ix, Q, cKDTree(np.concatenate([Q.mean(1), n[ix] * 0.1], 1))))
    if ws: log(f"车轮 {len(ws)} 个，{len(ref)} 种")
def pieces(P, sel):
    """选中的三角形按相连分成一个个小件"""
    from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
    ix = np.where(sel)[0]; lab = np.full(len(P), -1); W, i = weld(P[ix].reshape(-1, 3), 0.0008); F = i.reshape(-1, 3); e = np.concatenate([F[:, :2], F[:, 1:]]); n, l = connected_components(coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), shape=(len(W), len(W))), directed=False); lab[ix] = l[F[:, 0]]; return lab
def share_era(P, era, own, cor):
    """单块爆反砖和整组的爆反是同一批面：用同一份贴图坐标（按顶点位置对上）；返回每个角对应正主的哪个角"""
    q = np.round(P / 0.004).astype(np.int64) @ np.array([73856093, 19349663, 83492791]); s = np.sort(q, 1); k = s[:, 0] * 31 + s[:, 1] * 17 + s[:, 2]; src = np.where(~era)[0]; o = np.argsort(k[src]); src = src[o]; ks = k[src]; j = np.where(era)[0]; f = np.searchsorted(ks, k[j]); f = np.minimum(f, len(ks) - 1); ok = ks[f] == k[j]
    for a, b in zip(j[ok], src[f[ok]]):
        m = [np.where(q[b] == q[a, c])[0] for c in range(3)]
        if all(len(x) for x in m): own[a] = own[b]; cor[a] = cor[b][[x[0] for x in m]]
def star():
    """八一军徽（红底黄边），和微电影 99A 上的一样"""
    from PIL import Image, ImageDraw
    import math
    N = 1024; im = Image.new("RGBA", (N, N), (0, 0, 0, 0)); d = ImageDraw.Draw(im); c = N / 2
    st = lambda r: [(c + r * (1 if i % 2 == 0 else 0.382) * math.sin(i * math.pi / 5), c * 1.03 - r * (1 if i % 2 == 0 else 0.382) * math.cos(i * math.pi / 5)) for i in range(10)]
    Y = (214, 176, 92, 255); d.polygon(st(500), fill=Y); d.polygon(st(415), fill=(176, 34, 28, 255)); d.line([(c - 28, c - 78), (c - 40, c - 40), (c - 92, c + 18)], fill=Y, width=24); d.line([(c + 18, c - 84), (c + 46, c - 30), (c + 96, c + 18)], fill=Y, width=24); d.line([(c - 78, c + 70), (c + 78, c + 70)], fill=Y, width=26); return np.asarray(im.resize((512, 512), Image.LANCZOS)).astype(np.float32) / 255
def number(txt):
    from PIL import Image, ImageDraw, ImageFont
    f = ImageFont.truetype("/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf", 330); im = Image.new("RGBA", (768, 384), (255, 255, 255, 0)); bb = ImageDraw.Draw(im).textbbox((0, 0), txt, font=f); t = Image.new("RGBA", (bb[2] - bb[0], bb[3] - bb[1]), (255, 255, 255, 0)); ImageDraw.Draw(t).text((-bb[0], -bb[1]), txt, font=f, fill=(255, 255, 255, 255)); im.paste(t.resize((680, 330)), (44, 27)); return np.asarray(im).astype(np.float32) / 255
def remap(im, x, y, **kw):
    """任意多个点取色（cv2.remap 一边最多 32767，折成 64 列）"""
    n = len(x); k = -n % 64; x, y = (np.pad(np.asarray(v, np.float32), (0, k), mode="edge").reshape(-1, 64) for v in (x, y)); return np.concatenate([cv2.remap(im, x[i:i + 16384], y[i:i + 16384], cv2.INTER_LINEAR, **kw) for i in range(0, len(x), 16384)]).reshape(n + k, -1)[:n]
def clipimg(im, u, v):
    """贴花：u 向右、v 向上，0..1 之外透明"""
    h, w = im.shape[:2]; r = remap(im, u * w - 0.5, (1 - v) * h - 0.5, borderMode=cv2.BORDER_CONSTANT, borderValue=0); r[(u < 0) | (u > 1) | (v < 0) | (v > 1)] = 0; return r

# ---------------------------------------------------------------- 一辆
def other_side(P, n, fl, i, gap=0.04):
    """这几张面的位置上（1.4 厘米内）有没有别的面已经朝着背后那边。按朝向分六堆各查各的：自己不在那一堆里，完全贴在一起的也不会漏"""
    nn = np.where(fl[:, None], -n, n); ax = np.concatenate([np.eye(3), -np.eye(3)]); C = nn @ ax.T; k = np.argmin(C[i], 1); W = np.array([[1, 1, 1], [4, 1, 1], [1, 4, 1], [1, 1, 4]], float); W /= W.sum(1, keepdims=True); hit = np.zeros((len(i), 4), bool)
    for c in range(6):
        z = np.where(k == c)[0]
        if len(z):
            R = Rays(P[C[:, c] > 0.5])
            for q in range(4): p = (P[i[z]] * W[q][None, :, None]).sum(1); hit[z, q] = ~R.free(p - n[i[z]] * gap, n[i[z]], 2 * gap)
    return hit.sum(1) >= 2
def lid(P, n, far=0.12):
    """两层蒙皮只隔几厘米的飞机：每张面头顶上 4 厘米内有没有一层同朝向的盖着，隔多远（0 = 没有）"""
    import trimesh; from trimesh.ray.ray_pyembree import RayMeshIntersector as RI
    R = RI(trimesh.Trimesh(P.reshape(-1, 3), np.arange(len(P) * 3).reshape(-1, 3), process=False)); W = np.array([[1, 1, 1], [6, 1, 1], [1, 6, 1], [1, 1, 6], [3, 3, 1], [1, 3, 3], [3, 1, 3]], float); W /= W.sum(1, keepdims=True); o = np.zeros(len(P))
    for w in W:
        p = (P * w[None, :, None]).sum(1); loc, ri, ti = R.intersects_location(p + n * 0.004, n, multiple_hits=False); d = np.linalg.norm(loc - p[ri], axis=1); k = (d < far) & ((n[ti] * n[ri]).sum(1) > 0.85); np.maximum.at(o, ri[k], d[k])
    return o
def inner_flip(P, n, inn):
    """内壁（inn）和外皮完全贴在一起、又都朝外的：内壁翻过去朝里（不翻的话两张面打架，外皮上一片黑）"""
    fl = np.zeros(len(P), bool); ax = np.concatenate([np.eye(3), -np.eye(3)]); C = n @ ax.T; i = np.where(inn)[0]; k = np.argmax(C[i], 1); W = np.array([[1, 1, 1], [5, 1, 1], [1, 5, 1], [1, 1, 5]], float); W /= W.sum(1, keepdims=True); hit = np.zeros((len(i), 4), bool)
    for c in range(6):
        z = np.where(k == c)[0]
        if len(z):
            R = Rays(P[(C[:, c] > 0.5) & ~inn])
            for q in range(4): p = (P[i[z]] * W[q][None, :, None]).sum(1); hit[z, q] = ~R.free(p - n[i[z]] * 0.02, n[i[z]], 0.04)
    fl[i] = hit.sum(1) >= 2; return fl
WIN = dict(ah1s=[(-0.5, 6.1, -11.0), (1.5, 6.1, -11.0), (-0.5, 5.3, -14.3), (1.5, 5.3, -14.3), (0.5, 6.5, -13.7), (0.5, 7.0, -11.3), (0.5, 5.3, -15.6)])      # 整架一个颜色、风挡只是凹进去的一块：按那块平滑面片的中心认
def windows(P, n, A, pts, ang=12):
    from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components as cc
    W, i = weld(P.reshape(-1, 3), 0.004); F = i.reshape(-1, 3); E = np.sort(np.stack([F, F[:, [1, 2, 0]]], -1).reshape(-1, 2), 1); hk = E[:, 0].astype(np.int64) * len(W) + E[:, 1]; hf = np.repeat(np.arange(len(F)), 3); o = np.argsort(hk, kind="stable"); hk, hf = hk[o], hf[o]; a = np.where(hk[1:] == hk[:-1])[0]; f0, f1 = hf[a], hf[a + 1]; m = (n[f0] * n[f1]).sum(1) > np.cos(np.radians(ang)); nc, l = cc(coo_matrix((np.ones(m.sum()), (f0[m], f1[m])), shape=(len(F),) * 2), directed=False)
    ar = np.bincount(l, A); c = P.mean(1); ce = np.stack([np.bincount(l, A * c[:, j]) for j in range(3)], 1) / ar[:, None]; g = np.zeros(len(P), bool)
    for q in pts: d = np.where(ar > 1.5, np.linalg.norm(ce - np.array(q), axis=1), 9); j = int(d.argmin()); assert d[j] < 0.4, (q, d[j]); g |= l == j
    return g
INNER = dict(mi24=r"kabina")      # 座舱内壁的材质
def shape(kind, key, size=2048, log=print, skin=None):
    """skin：整机换成这个颜色（sRGB，桨叶除外）——攻击-11、攻击-2、直-20 借的外形"""
    t0 = time.time(); rng = np.random.default_rng(5); veh = kind == "veh"; info, B, mats, pre = gather(kind, key, log); T = [b for b in B if b["tex"]]; heli = not veh and any(b["g"].startswith("Rotor") for b in B)
    P = np.concatenate([b["P"] for b in T]); UV = np.concatenate([b["UV"] for b in T]); bi = np.repeat(np.arange(len(T)), [len(b["P"]) for b in T]); M = np.array([b["mat"] for b in T])[bi]; g = np.array([b["g"] for b in T], object)[bi]; kd = np.array([b["k"] or "" for b in T], object)[bi]
    n = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]); A = np.linalg.norm(n, axis=1); ok = A > 1e-8; P, UV, bi, M, g, kd, n, A = P[ok], UV[ok], bi[ok], M[ok], g[ok], kd[ok], n[ok] / A[ok][:, None], A[ok] / 2; NT = len(P); own = np.arange(NT); gu = sorted(set(g)); gid = np.searchsorted(np.array(gu, object), g)
    if key in INNER:
        f_ = inner_flip(P, n, np.array([bool(re.search(INNER[key], m["name"])) for m in mats])[M]); P[f_] = P[f_][:, ::-1]; UV[f_] = UV[f_][:, ::-1]; n[f_] *= -1; log(f"贴着外皮的内壁翻回里面 {f_.sum()} 面")
    # 履带、看得见的程度
    trk = np.zeros(NT, bool)
    if veh:
        from embed import track; m_ = (kd != "era") & (kd != "erag"); Sd = dict(P=P[m_], G=gid[m_], T=trk[m_]); track(Sd, [dict(id=i, g=x, p={}, clear=False) for i, x in enumerate(gu)], log); trk[m_] = Sd["T"]      # 一排一样的爆反砖不是履带板
        if trk.any():      # 只留履带那一条带子里的：太靠中间的、比履带上沿高的是别的小件；最低的一块不着地 = 整个认错了（轮式车）
            k = np.where(trk)[0]; l_, lo, hi = comps(P[k]); c_ = (lo + hi) / 2; w_ = np.bincount(l_, A[k], len(lo)); o_ = np.argsort(np.abs(c_[:, 0])); cw = np.cumsum(w_[o_]) / w_.sum(); xi = np.abs(c_[o_, 0])[np.searchsorted(cw, 0.12)]; o_ = np.argsort(c_[:, 1]); cw = np.cumsum(w_[o_]) / w_.sum(); yt = c_[o_, 1][np.searchsorted(cw, 0.9)]
            good = (np.abs(c_[:, 0]) > max(xi - 0.45, 0.45 * np.abs(P[..., 0]).max())) & (c_[:, 1] < yt + 0.5); trk[k[~good[l_]]] = False
            if key in ("jltv",) or not trk.any() or P[trk][..., 1].min() > 0.4: trk[:] = False
        nmt = np.array([cls(mats[b["mat"]]["name"].split("__")[-1].replace(pre[:-2], "")) == "track" for b in T])[bi]; trk |= nmt & np.array([x == "Body" for x in gu])[gid]; trk &= m_
    if os.environ.get("FTTRK"): c_ = P[trk].mean(1) if trk.any() else np.zeros((1, 3)); print(f"{kind}/{key} 履带面 {trk.sum()} 高 {np.percentile(c_[:, 1], [2, 50, 98, 100]).round(2)} 横 {np.percentile(np.abs(c_[:, 0]), [0, 2, 98]).round(2)} 名字认的 {nmt.sum()} 块 {sorted(set(np.array([b['name'].split('__')[1] for b in T])[bi[trk]]))[:12]}"); raise SystemExit
    mov = np.array([bool(re.match(r"^(W\d|Leg)", x)) if veh else not re.match(r"^(Body|Fold|Tip|Pit)", x) for x in gu])[gid]      # 会转、会开合的：自己跟自己算明暗（舱门、起落架、车轮、桨），也不去挡别的
    occ = (kd != "era") & (kd != "erag") & ~(mov & (not veh)); occ2 = (kd != "era") & ~(mov & (not veh)); allP = P[occ2]; RM = {int(q): Rays(P[gid == q]) for q in np.unique(gid[mov])}
    tur = np.array([bool(re.match(r"^(Turret|Gun|Rws|Agl)", x)) for x in gu])[gid] if veh else np.zeros(NT, bool); vis = np.zeros(NT, np.float32); piv = vec(info["tur"]) if veh and info.get("tur") else np.zeros(3)
    ns = np.clip(np.ceil(A * S * S / 0.012), 1, 48).astype(int); si = np.repeat(np.arange(NT), ns); r1, r2 = np.sqrt(rng.random(len(si))), rng.random(len(si)); fst = np.concatenate([[0], np.cumsum(ns)[:-1]]); r1[fst] = 2 / 3; r2[fst] = 0.5; bc = np.stack([1 - r1, r1 * (1 - r2), r1 * r2], 1)[..., None]
    def look(nr):
        """从面的这一侧（nr 朝向）能看见多少天空：0 = 完全看不见"""
        vis = np.zeros(NT, np.float32); pp0 = None
        for yaw in ((0, 120, 240) if tur.any() else (0,)):
            W = P.copy(); wn = nr.copy()
            if yaw: W[tur] = rotY(P[tur], piv, yaw); wn[tur] = rotY(nr[tur], np.zeros(3), yaw)
            R = Rays(W[occ]); pp = (W[si] * bc).sum(1); eg = (kd == "erag") | (kd == "era"); RE = Rays(W[occ2]) if eg.any() else None      # 爆反盒之间互相挡，但不挡车体
            for j in range(0, len(si), 60000):
                k = si[j:j + 60000]; d = cosdirs(wn[k], 12, rng); org = np.repeat(pp[j:j + 60000] + wn[k] * 0.015, 12, 0); fr_ = R.free(org, d.reshape(-1, 3), 90.0).reshape(-1, 12)
                if RE is not None:
                    z_ = eg[k]
                    if z_.any(): fr_[z_] = RE.free(org.reshape(-1, 12, 3)[z_].reshape(-1, 3), d[z_].reshape(-1, 3), 90.0).reshape(-1, 12)
                if not veh:
                    for q_, r_ in RM.items():
                        z_ = gid[k] == q_
                        if z_.any(): fr_[z_] = r_.free(org.reshape(-1, 12, 3)[z_].reshape(-1, 3), d[z_].reshape(-1, 3), 90.0).reshape(-1, 12)
                q = (fr_ * (np.where(d[..., 1] > -0.1, 1, 0.45) if veh else 1)).mean(1); np.maximum.at(vis, k, q.astype(np.float32))
        return vis
    vis = look(n); vb = look(-n); cen = P.mean(1)
    cor = np.tile(np.arange(3), (NT, 1))
    if veh:
        share_wheels(P, n, g, M, np.maximum(vis, vb), own, cor, log); wh_ = [i for i, x in enumerate(gu) if re.match(r"^W\d", x)]
        if trk.any(): lab = pieces(P, trk); lab[np.isin(gid, wh_)] = -1; own = share(P, lab, M, vis, own, 3, log, "履带小件")
    if (kd == "era").any(): share_era(P, kd == "era", own, cor)
    # 朝里的面翻过来（上面已经盖着一层朝外的不用翻）；单层薄片两面都看得见的，出模型时补一张背面。一样的零件跟着正主走
    cand = (vb > 0.03) & (vb > vis * 2) & (kd != "inside"); fl = np.zeros(NT, bool); dup = np.zeros(NT, bool)
    if cand.any():
        i = np.where(cand)[0]; bare = np.zeros(NT, bool); e_ = kd == "erag"
        for z_ in (e_, ~e_):      # 盖着 = 同一个平面上（1.5 厘米内）另有一层朝外的；爆反板只跟爆反板比
            i_ = i[z_[i]]
            if len(i_): bare[i_] = Rays(P[(vis > 0.02) & ~cand & (kd != "era") & z_]).free(cen[i_] - n[i_] * 0.04, n[i_], 0.055) > 0
        npt, pt = patches(P); sf, sb = np.bincount(pt, A * vis, npt), np.bincount(pt, A * vb * bare, npt); fl = (sb > sf * 3)[pt] & (kd != "inside"); fl |= bare & (vis <= 0)
    i = np.where((vis > 0.05) & (vb > 0.05) & (kd != "era"))[0]
    if len(i):      # 单层薄片两面都看得见：背后没有别的面顶着的才补；补重了会和人家的正面叠在一起闪
        i = i[~other_side(P, n, fl, i)]; hq = np.sort(np.round(P[i] / 0.004).astype(np.int64) @ np.array([73856093, 19349663, 83492791]), 1) @ np.array([31, 17, 1]); dup[i[np.unique(hq, return_index=True)[1]]] = True      # 一模一样叠两张的只补一次
    if os.environ.get("FTDUMP"): np.savez(os.environ["FTDUMP"], P=P, n=n, vis=vis, vb=vb, cand=cand, bare=bare, fl=fl, dup=dup, kd=kd.astype(str), bi=bi, own=own, pt=pt, nm=np.array([b["name"] for b in B if b["tex"]])); raise SystemExit
    fl, dup = fl[own], dup[own]; P[fl] = P[fl][:, ::-1]; UV[fl] = UV[fl][:, ::-1]; n[fl] *= -1; vis[fl] = np.maximum(vis[fl], vb[fl]); cor[fl] = 2 - cor[fl][:, ::-1]
    log(f"翻过来 {fl.sum()} 面，补背面 {dup.sum()} 面")
    real = own == np.arange(NT)
    log(f"{len(T)} 块贴图、{len(B) - len(T)} 块照旧，{NT} 面，单独画 {real.sum()} 面，{time.time() - t0:.1f}s")
    # 法线：每组单独焊点、折角 34°
    CN = np.zeros((NT, 3, 3)); sharp = []
    for q in range(len(gu)):
        ix = np.where((gid == q) & (kd != "era"))[0]
        for ix in (ix, np.where((gid == q) & (kd == "era"))[0]):
            if not len(ix): continue
            W, i = weld(P[ix].reshape(-1, 3), 0.004); F = i.reshape(-1, 3); fn, fa = n[ix], A[ix]; CN[ix] = corner_normals(F, fn, fa, len(W), 34)
            E = np.stack([F, F[:, [1, 2, 0]]], -1).reshape(-1, 2); k = np.sort(E, 1); hk = k[:, 0] * len(W) + k[:, 1]; hf = np.repeat(np.arange(len(F)), 3); hc = np.tile(np.arange(3), len(F)); o = np.argsort(hk, kind="stable"); hk, hf, hc = hk[o], hf[o], hc[o]; a = np.where(hk[1:] == hk[:-1])[0]
            fa_, fb_ = hf[a], hf[a + 1]; dd = (fn[fa_] * fn[fb_]).sum(1); opp = W[F[fb_, (hc[a + 1] + 2) % 3]]; con = ((opp - W[F[fa_, hc[a]]]) * fn[fa_]).sum(1) < -1e-4; m = (dd < 0.86) & (dd > -0.35) & con      # 向外凸、折角 31°～110° 的棱
            for f0, c0, f1 in ((fa_[m], hc[a][m], fb_[m]), (fb_[m], hc[a + 1][m], fa_[m])): sharp.append(np.stack([ix[f0], c0, ix[f1]], 1))
    sharp = np.concatenate(sharp) if sharp else np.zeros((0, 3), int); sharp = sharp[real[sharp[:, 0]]]
    cov = np.zeros(NT) if veh else lid(P, n)      # 被另一层蒙皮盖着的：后画，明暗按外面那层算
    # 拆片、排版
    cf = np.zeros((0, 2), np.int64); kept = {}; hs_ = size // 2
    for tr in range(7):      # 一片里里外两层投影叠在一起的（垂尾外皮和里层的背面）：找出来、拆开、重排
        ch = np.full(NT, -1); nc = 0
        for q in range(len(gu)):
            for v_ in (0, 1):
                ix = np.where((gid == q) & real & (trk == bool(v_)))[0]
                if not len(ix): continue
                loc = np.full(NT, -1); loc[ix] = np.arange(len(ix)); c_ = loc[cf]; c_ = c_[(c_ >= 0).all(1)]
                if kept.get((q, v_), (None, -1))[1] != len(c_): kept[q, v_] = (charts(P[ix], n[ix], A[ix], c_), len(c_))
                l, m = kept[q, v_][0]; ch[ix] = l + nc; nc += m
        r3 = np.where(real)[0]; cr = ch[r3]; ax = np.zeros((nc, 3)); np.add.at(ax, cr, n[r3] * A[r3][:, None]); ax /= np.linalg.norm(ax, axis=1, keepdims=True) + 1e-12; up = np.where(np.abs(ax[:, 1:2]) < 0.9, np.array([[0., 1, 0]]), np.array([[0, 0, -1.]])); uu = np.cross(up, ax); uu /= np.linalg.norm(uu, axis=1, keepdims=True); vv = np.cross(ax, uu)      # 从外面看：u 向右、v 向上
        P2 = np.stack([(P[r3] * uu[cr][:, None]).sum(-1), (P[r3] * vv[cr][:, None]).sum(-1)], -1) * S; an = np.radians(np.arange(0, 90, 5)); Rr = np.stack([np.cos(an), np.sin(an)], 1); ai, lo, wh = _rects(P2, cr, nc, Rr); v90 = np.zeros(nc); np.maximum.at(v90, cr, vis[r3]); hid = v90 <= 0; HB = 10
        w = np.select([v90 < 0.03, v90 < 0.1], [0.55, 0.8], 1.0); q = np.zeros(nc, int); q[cr] = r3; w = w * np.where((kd[q] == "inside") & (v90 < 0.1), 0.5, 1) * np.array([0.85 if re.match(r"^W\d", x) else 1 for x in gu])[gid[q]]; pad = 2 if size <= 2048 else 3; sh_ = np.where(~hid)[0]; s, pos_, box_ = pack(np.concatenate([wh[sh_], [[1e-6, 1e-6]]]), np.concatenate([w[sh_], [1.0]]), size, pad, HB); pos = np.zeros((nc, 2), int); box = np.full((nc, 2), HB); pos[:] = pos_[-1]; pos[sh_] = pos_[:-1]; box[sh_] = box_[:-1]
        X = P2[..., 0] * Rr[ai[cr], 0][:, None] + P2[..., 1] * Rr[ai[cr], 1][:, None]; Y = -P2[..., 0] * Rr[ai[cr], 1][:, None] + P2[..., 1] * Rr[ai[cr], 0][:, None]; eff = w * s; lim = ((box - 1 - 2 * pad) / np.maximum(wh * eff[:, None], 1e-9)).min(1); eff = eff * np.minimum(lim, 1)      # 太长的片单独缩一点；看不见的缩进小格子
        x = (X - lo[cr, 0][:, None]) * eff[cr][:, None] + pos[cr, 0][:, None] + pad + 0.5; y = size - ((Y - lo[cr, 1][:, None]) * eff[cr][:, None] + pos[cr, 1][:, None] + pad + 0.5); T2 = np.zeros((NT, 3, 2)); T2[r3] = np.stack([x, y], -1); T2 = np.take_along_axis(T2[own], cor[..., None], 1); rv = r3[~hid[cr]]; rv = rv[np.lexsort((-vis[rv], cov[rv] > 0))];
        a_, x_ = _raster(T2[rv] / 2, hs_, hs_, rv.astype(np.int32)); b_, y_ = _raster(T2[rv][::-1] / 2, hs_, hs_, rv[::-1].astype(np.int32)); at = lambda i, w: (P[i] * np.stack([1 - w[:, 0] - w[:, 1], w[:, 0], w[:, 1]], 1)[..., None]).sum(1); k = (a_ >= 0) & (b_ >= 0) & (a_ != b_); d_ = np.linalg.norm(at(a_[k], x_[k]) - at(b_[k], y_[k]), axis=1) > np.maximum(0.05, 3.0 / (eff[ch[a_[k]]] * S)); e_ = np.stack([a_[k][d_], b_[k][d_]], 1); lap = 100 * len(e_) / max((a_ >= 0).sum(), 1)
        if tr == 0: lap0 = lap
        if not len(e_) or tr == 6: break
        cf = np.unique(np.concatenate([cf, e_, e_[:, ::-1]]), axis=0)
    log(f"里外两层叠在一起的 {lap0:.2f}% → {lap:.2f}%（拆了 {tr} 遍）")
    if os.environ.get("FTOVL"): raise SystemExit
    I, Bc = _raster(T2[rv], size, size, rv.astype(np.int32)); mask = I >= 0; t = I[mask]; b = Bc[mask]; b = np.stack([1 - b[:, 0] - b[:, 1], b[:, 0], b[:, 1]], 1)[..., None]
    if os.environ.get("FTDBG"):
        q1 = np.bincount(cr, minlength=nc); a1 = np.bincount(cr, A[r3] * S * S, minlength=nc); kn = np.array(["履带" if trk[x] else "车轮" if re.match(r"^W\d", g[x]) else (kd[x] or "车体") for x in q])
        for x in sorted(set(kn)): z = kn == x; log(f"  {x}：{z.sum()} 片，{q1[z].sum()} 面，{a1[z].sum():.1f} 平方米，占格子 {box[z].prod(1).sum() / size ** 2 * 100:.1f}%，单面片 {(q1[z] == 1).sum()}，看不见 {(v90[z] < 0.02).sum()}")
    log(f"{nc} 片，正常处 {1000 / s:.1f} 毫米一个像素，占用 {100 * mask.mean():.0f}%，{time.time() - t0:.1f}s")
    b = b.astype(np.float32); interp = lambda V: np.concatenate([(V[t[i:i + 500000]].astype(np.float32) * b[i:i + 500000]).sum(1) for i in range(0, len(t), 500000)]); p = interp(P); nn = interp(CN); nn /= np.linalg.norm(nn, axis=1, keepdims=True) + 1e-9; u0 = interp(UV); del b, Bc, I; O = np.stack([p[:, 0], -p[:, 2], p[:, 1]], 1) * np.float32(S); h = p[:, 1] * S; mpp = (1 / eff[ch[t]]).astype(np.float32)      # 每像素几米
    # 棱边：到最近的凸棱多远、棱那边朝哪
    e0 = T2[sharp[:, 0], sharp[:, 1]]; e1 = T2[sharp[:, 0], (sharp[:, 1] + 1) % 3]; D = np.full((size, size), 255, np.uint8); Ei = np.full((size, size), -1, np.int32); _lines(D, Ei, np.concatenate([e0, e1], 1), np.arange(len(sharp), dtype=np.int32)); dt, lb = cv2.distanceTransformWithLabels(D, cv2.DIST_L2, 5, labelType=cv2.DIST_LABEL_PIXEL); L = np.zeros(lb.max() + 1, np.int32); L[lb[D == 0]] = Ei[D == 0]; ei = L[lb[mask]]; same = ch[sharp[ei, 0]] == ch[t]; dm = np.where(same, dt[mask] * mpp, 9.0); rad = np.maximum(0.011, 1.4 * mpp); bev = np.clip(1 - dm / rad, 0, 1).astype(np.float32)
    # 环境光遮蔽：半分辨率算，再按片插回来
    K = max(2, size // 1024); hs = np.zeros((size, size), bool); hs[::K, ::K] = True; hm = hs[mask]; seed = np.where(hm)[0]; ao = np.ones(len(t), np.float32); far = 7.0 if veh else 5.0; Rall = Rays(allP); hull = veh & tur.any() & ~tur[t]; Rh = Rays(P[occ & ~tur]) if veh and tur.any() else None
    def occl(R, k, m=40):
        o = np.empty(len(k), np.float32)
        for j in range(0, len(k), 40000): kk = k[j:j + 40000]; d = cosdirs(nn[kk], m, rng); o[j:j + 40000] = R.free(np.repeat(p[kk] + nn[kk] * (0.03 + cov[t[kk]])[:, None], m, 0), d.reshape(-1, 3), far).reshape(-1, m).mean(1)
        return o
    a = occl(Rall, seed)
    if (kd == "erag").any():      # 爆反底下的车体：有的型号不挂爆反，按没挂的算七成
        k = np.where(~np.isin(kd[t[seed]], ["era", "erag"]))[0]; a[k] = 0.3 * a[k] + 0.7 * occl(Rays(P[occ]), seed[k])
    if Rh is not None: k = hull[seed]; a[k] = 0.5 * a[k] + 0.5 * occl(Rh, seed[k])
    for q_, r_ in RM.items():
        z_ = np.where(gid[t[seed]] == q_)[0]
        if len(z_): b_ = occl(r_, seed[z_]); a[z_] = b_ * (np.clip(a[z_].mean() / max(b_.mean(), 1e-3), 0.6, 1.0) if veh else 1.0)      # 车轮会转：车体的遮挡只取一个平均数
    hz = size // K; G = np.zeros((hz, hz), np.float32); C = np.full((hz, hz), -1, np.int64); hy, hx = np.where(mask & hs); G[hy // K, hx // K] = a; C[hy // K, hx // K] = ch[t[seed]]; yy, xx = np.where(mask); ct = ch[t]; num = np.zeros(len(t), np.float32); den = num.copy()
    for dy in (-1, 0, 1, 2):
        for dx in (-1, 0, 1, 2): a, c_ = np.clip(yy // K + dy, 0, hz - 1), np.clip(xx // K + dx, 0, hz - 1); wt = np.maximum(0, 2 - np.abs((yy - K * a) / K)) * np.maximum(0, 2 - np.abs((xx - K * c_) / K)) * (C[a, c_] == ct); num += G[a, c_] * wt; den += wt
    miss = den <= 0; ao = np.where(miss, 1, num / np.maximum(den, 1e-6)).astype(np.float32)
    if miss.any():      # 小片一个种子都没有：每片算几点取平均
        k = np.where(miss)[0]; o = np.argsort(ct[k], kind="stable"); k = k[o]; cu, f0, cn = np.unique(ct[k], return_index=True, return_counts=True); rk = np.arange(len(k)) - np.repeat(f0, cn); stp = np.maximum(1, np.repeat(cn, cn) // 6); pick = rk % stp == 0; v_ = occl(Rall, k[pick], 24); ci = np.repeat(np.arange(len(cu)), cn); mv = np.bincount(ci[pick], v_, len(cu)) / np.maximum(np.bincount(ci[pick], minlength=len(cu)), 1); ao[k] = mv[ci]
    if os.environ.get("FTAO"): np.savez(os.environ["FTAO"], p=p[::7], nn=nn[::7], ao=ao[::7], t=t[::7], P=P, n=n, CN=CN, allP=allP, T2=T2, ch=ch, v90=v90, vis=vis, wh=wh, eff=eff, pos=pos, box=box, own=own, bi=bi); raise SystemExit
    log(f"遮蔽，{time.time() - t0:.1f}s")
    G_ = locals(); return {k: G_[k] for k in KEEP2}
KEEP2 = "veh M t NT key mask gid kd skin trk heli O nn fl size n ct Rr ei kind info B T bi P CN vis dup mats own A gu pre ao sharp ai same T2 cen bev UV uu vv t0 u0 h mpp p".split()
def bake(kind, key, size=2048, log=print, skin=None):
    """几何那一半（拆片、排版、棱边、明暗：慢）+ 上色那一半。FTCACHE=目录：几何那一半存下来，改颜色时不用重算"""
    d = os.environ.get("FTCACHE"); f = d and f"{d}/{kind}_{key}_{size}.pkl"
    if f and os.path.isfile(f):
        import pickle; C = pickle.load(open(f, "rb")); C["skin"] = skin; C["t0"] = time.time(); i_, B_, C["mats"], _ = gather(kind, key, log)
    else:
        C = shape(kind, key, size, log, skin)
        if f: import pickle; os.makedirs(d, exist_ok=True); pickle.dump(C, open(f, "wb"), 4)
    return colour(C, log)
def colour(C, log):
    veh, M, t, NT, key, mask, gid, kd, skin, trk, heli, O, nn, fl, size, n, ct, Rr, ei, kind, info, B, T, bi, P, CN, vis, dup, mats, own, A, gu, pre, ao, sharp, ai, same, T2, cen, bev, UV, uu, vv, t0, u0, h, mpp, p = (C[k] for k in KEEP2)
    # 颜色
    col = np.zeros((len(t), 3), np.float32); rg = np.zeros(len(t), np.float32); mt = rg.copy(); hh = rg.copy(); mi = M[t]; wheel = np.array([bool(re.match(r"^W\d", x)) for x in gu])[gid[t]]; ink = (kd[t] == "inside") & (vis[t] < 0.06); gunq = np.zeros(NT, np.float32)
    for q_ in [i for i, x in enumerate(gu) if veh and re.match(r"^Gun", x)]:      # 细长的炮管落一层沙：微电影里那两辆厚，别的薄一点（看得见迷彩）；导弹筒、并排的高炮不算
        z_ = gid == q_; f_ = z_ & (cen[:, 2] < np.percentile(cen[z_, 2], 1) * 0.5 + np.percentile(cen[z_, 2], 99) * 0.5); w_ = np.ptp(P[f_].reshape(-1, 3), 0) if f_.any() else np.ones(3) * 9
        if max(w_[0], w_[1]) < 2.4 and w_[2] > 4.5: gunq[z_] = GUNQ.get(key, 0.36)
    muz_ = None
    if veh and (gunq > 0).any():      # 炮口：火药熏黑的一截
        z_ = gunq > 0; mz = float(np.percentile(P[z_][..., 2], 0.2)); muz_ = np.where(gunq[t] > 0, ss((p[:, 2] - mz) * S, 0.42, 0.0), 0).astype(np.float32) * 0.85
    gunq = gunq[t]
    win = windows(P, n, A, WIN[key])[t] if key in WIN else None
    def jobs():
        for i in np.unique(mi):
            k = np.where(mi == i)[0]; m = mats[i]; tx = m["tex"]; a = rt = None
            if tx is not None:      # 每张面单独看：原图几个像素对图集一个像素。平铺的大面、挤成一点的小面只管自己，不能拿来平均（平均过一次，整张迷彩被缩成 32×32 糊掉了）
                a = tx.m[0][..., :3]; ht, wt = a.shape[:2]; tu, ti = np.unique(t[k], return_inverse=True); area = lambda q: np.abs((q[:, 1, 0] - q[:, 0, 0]) * (q[:, 2, 1] - q[:, 0, 1]) - (q[:, 2, 0] - q[:, 0, 0]) * (q[:, 1, 1] - q[:, 0, 1])); pa = area(T2[tu]); rf = np.sqrt(area(UV[tu] * np.array([wt, ht])) / np.maximum(pa, 1e-9)); o = np.argsort(rf); cw = np.cumsum(pa[o]); rt = float(rf[o][min(np.searchsorted(cw, cw[-1] / 2), len(o) - 1)])
                if min(ht, wt) >= 16 and rt < 0.7: a = crisp(a, 4 if rt < 0.4 else 2)
                else: a = np.clip(np.floor(np.log2(np.maximum(rf, 1)) + 0.3), 0, max(len(tx.m) - 3, 0)).astype(np.int8)[ti]
                if os.environ.get("FTRT"): ro = (area(UV[tu] * np.array([wt, ht])).sum() / max(pa.sum(), 1e-9)) ** 0.5; log(f"  材质 {m['name'][:26]:26} 原图 {ht}×{wt}：以前按 {ro:.2f} 缩，应该按 {rt:.2f}，占 {100 * len(k) / len(t):.0f}%" + (" 〈糊〉" if ro > rt * 1.9 and ro > 1.6 else ""))
            for j in range(0, len(k), 600000): yield i, k[j:j + 600000], m, tx, (a[j:j + 600000] if a is not None and a.ndim == 1 else a)
    FT = veh and key not in ("ztz99a2", "t90m")      # 这两种照片子来；别的要认得出原来的涂装
    SK = vehskin.SKIN.get(key, {}) if veh else {}; gn_ = np.array(gu, dtype=str)[gid[t]] if veh else None; O3 = O; N3 = np.stack([nn[:, 0], -nn[:, 2], nn[:, 1]], 1) if veh else None; tyre = tyres(P, gid, gu, key)[t] if veh else np.zeros(len(t), np.int8)
    if veh and tyre.any(): c0_ = p; rr_ = WR[key][gid[t]]; tr_ = np.hypot(c0_[:, 1] - rr_[:, 0], c0_[:, 2] - rr_[:, 1]) / np.maximum(rr_[:, 2], 1e-6)
    if veh:      # 过暗的贴图（布雷德利：漆面只有六十级亮度里的头十级）整张提亮：车身漆面亮的那四分之一对到真漆的反射率
        q_ = np.arange(0, len(t), 97); l_ = np.zeros(len(q_), np.float32)
        for i in np.unique(mi[q_]):
            z_ = mi[q_] == i; tx = mats[i]["tex"]; l_[z_] = ((sample(tx.m[min(2, len(tx.m) - 1)][..., :3].astype(np.float32), u0[q_[z_]]) if tx is not None else np.ones((z_.sum(), 3), np.float32)) * mats[i]["rgb"]) @ np.array([0.2126, 0.7152, 0.0722], np.float32)
        body_ = ~trk[t[q_]] & ~wheel[q_]; hi_ = float(np.percentile(l_[body_], 75)) if body_.any() else 1.0; gain = SK.get("gain") or (min(0.075 / max(hi_, 1e-4), 6.0) if hi_ < 0.03 else 1.0)
        if gain != 1: log(f"贴图过暗（漆面 {hi_:.4f}），提亮 {gain:.1f} 倍"); mats = [dict(m, rgb=np.asarray(m["rgb"], np.float32) * gain) for m in mats]
    for i, k, m, tx, a in jobs():
        nm = m["name"].replace(pre[:-2], ""); kc = cls(nm); gm = own_mat(CAR, key, m["name"]); gz = gm.get("glass")
        if tx is not None:
            if a.ndim == 1:
                src = np.empty((len(k), 3), np.float32)
                for l_ in np.unique(a): q = np.where(a == l_)[0]; src[q] = sample(tx.m[l_][..., :3].astype(np.float32), u0[k[q]])
            else: src = sample(a, u0[k])
            src = src * m["rgb"]
        else: src = np.tile(m["rgb"], (len(k), 1)).astype(np.float32)
        if not veh and (key in WIN or (tx is None and float(m["rgb"].mean()) > 0.10)):      # 整架一个颜色的模型（AH-1S）：桨叶换成深灰
            z_ = np.array([bool(re.match(r"^T?Rotor", x)) for x in gu])[gid[t[k]]]; src[z_] = (0.034, 0.035, 0.037)
        if skin is not None:
            pr = np.array([bool(re.match(r"^(Prop|Rotor|TRotor)", x)) for x in gu])[gid[t[k]]]; l_ = src @ np.array([0.2126, 0.7152, 0.0722], np.float32); dk = np.clip(l_ / 0.03, 0, 1) if tx is None else np.ones(len(k), np.float32); ge = np.array([x.startswith("Gear") for x in gu])[gid[t[k]]]; src = np.where(ge[:, None], src, np.where(pr[:, None], srgb2lin(np.array([58, 60, 62]) / 255.), srgb2lin(np.array(skin) / 255.) * (0.35 + 0.65 * dk)[:, None])).astype(np.float32)
        tk = trk[t[k]]; wk = wheel[k]
        if win is not None and win[k].any():
            z_ = win[k]; g_ = k[z_]; col[g_] = (0.014, 0.019, 0.022); rg[g_] = 0.07; mt[g_] = 0.0; k, src, tk, wk = k[~z_], src[~z_], tk[~z_], wk[~z_]
        if veh and SK.get("blueglass"):      # 原贴图把车窗画成一块蓝：换成深色玻璃
            z_ = (src[:, 2] > src[:, 0] * 1.18) & (src[:, 2] > src[:, 1] * 1.02) & (src[:, 2] > 0.03)
            if z_.any(): g_ = k[z_]; col[g_] = (0.014, 0.019, 0.022); rg[g_] = 0.07; mt[g_] = 0.0; k, src, tk, wk = k[~z_], src[~z_], tk[~z_], wk[~z_]
            if not len(k): continue
        if gz:
            z_ = np.array([x.startswith(gz) for x in gu])[gid[t[k]]]
            if "box" in gm: bx = gm["box"]; z_ = z_ & (np.abs(p[k, 0]) < bx[0]) & (p[k, 1] > bx[1]) & (p[k, 2] > bx[2]) & (p[k, 2] < bx[3]) & (src.mean(1) < gm["dark"])
            g_ = k[z_]; col[g_] = (0.014, 0.019, 0.022); rg[g_] = 0.07; mt[g_] = 0.0; k, src, tk, wk = k[~z_], src[~z_], tk[~z_], wk[~z_]
            if not len(k): continue
        if kc == "glass" and not tk.any():
            l_ = src @ np.array([0.2126, 0.7152, 0.0722], np.float32); c_ = src.mean(0)
            if veh and tx is not None and c_[0] > c_[2] * 1.5 and l_.mean() > 0.15: q = l_ < 0.06; g_ = k[q]; col[g_] = (0.012, 0.018, 0.024); rg[g_] = 0.08; mt[g_] = 0.0; k, src, tk, wk = k[~q], src[~q], tk[~q], wk[~q]; kc = "paint"
            elif re.search(r"head_?light", nm, re.I): col[k] = src * 0.85; rg[k] = 0.14; mt[k] = 0.0; continue
            else: col[k] = (0.012, 0.018, 0.024); rg[k] = 0.08; mt[k] = 0.0; continue
        ru = vehskin.rule(key, nm) if veh else None
        if ru and ru["kind"] == "glass": col[k] = (0.012, 0.018, 0.024); rg[k] = 0.08; mt[k] = 0.0; continue
        if ru and ru["kind"] == "track": tk = np.ones(len(k), bool)
        if veh and not (ru and ru["kind"] in ("cloth", "rubber", "wood")): src = vehskin.recolor(key, nm, src, tx is not None, O3[k], N3[k], gn_[k])
        oa = {} if veh or skin is not None else own_mat(CAR, key, m["name"])
        if "rgb" in oa: src = np.tile(np.array(oa["rgb"], np.float32), (len(k), 1))
        if veh or heli:
            def run(q, src, **kw):
                j = k[q]; src = src[q]
                if FT: l_ = src @ np.array([0.2126, 0.7152, 0.0722], np.float32); src = src * (np.clip(l_ / m.setdefault("lg", float(np.exp(np.log(l_ + 0.004).mean()))), 0.2, 5) ** SK.get("con", 0.28))[:, None]      # 落沙、脏污会把迷彩的深浅往中间挤：先把反差拉开一点，出来正好和原来差不多
                col[j], rg[j], mt[j], hh[j] = paint(src, O[j], nn[j, 1].astype(np.float32), h[j], bev[j], ao[j], low=gunq[j] if veh else None, soft=FT or heli, mud=(0.85 if veh else 0.0), soot=(muz_[j] if muz_ is not None and muz_[j].any() else None), **kw)
            lum = m.setdefault("lum", float(src.mean())); air = dict(rough=0.55, dust=0.12, wear=0.25) if heli else dict(rough=0.74, dust=0.5 if FT else 0.62, wear=0.7)
            if kc == "light": air.update(rough=0.3, dust=0.3, wear=0)
            ow = own_mat(WHEEL, key, m["name"]); oc = own_mat(CAR, key, m["name"]); flat_ = lambda o: np.tile(np.array(o.pop("rgb"), np.float32), (len(src), 1)) if "rgb" in o else src
            if tk.any(): l_ = src @ np.array([0.2126, 0.7152, 0.0722], np.float32); run(tk, np.array([0.075, 0.066, 0.058], np.float32) * (np.clip(l_ / m.setdefault("tl", float(l_[tk].mean()) + 1e-4), 0.3, 2.4)[:, None] if tx is not None else np.ones((len(src), 1), np.float32)), rough=0.62, dust=0.52, wear=0.9, flat=0.34, grime=0.6, metal=0.25)
            if ru and ru["kind"] in ("cloth", "rubber", "wood"):      # 帆布、胶、木头：各用各的颜色，原贴图的明暗留着
                l_ = src @ np.array([0.2126, 0.7152, 0.0722], np.float32); d_ = np.clip(l_ / max(m.setdefault("cl", float(np.median(l_)) + 1e-4), 1e-4), 0.3, 2.2)[:, None] ** 0.9 if tx is not None else 1.0; c_ = vehskin.lin({"cloth": ru.get("col"), "rubber": (40, 39, 38), "wood": (128, 96, 62)}[ru["kind"]])
                run(~tk, np.tile(c_, (len(src), 1)) * d_, rough=0.92, dust=0.42, wear=0, grime=0.7); continue
            q = wk & ~tk & (tyre[k] == 1) & (tr_[k] > 0.865) & (key not in STEELRIM) if tyre.any() else np.zeros(len(k), bool)
            if q.any(): run(q, np.full((len(src), 3), 0.024, np.float32) * np.clip(src @ np.array([0.2126, 0.7152, 0.0722], np.float32) / 0.05, 0.6, 1.4)[:, None], rough=0.88, dust=0.55, flat=0.20, wear=0, grime=0.4); wk = wk & ~q; tk = tk | False; src = src.copy(); done_ = q
            else: done_ = np.zeros(len(k), bool)
            q = wk & ~tk
            if q.any(): dark = kc == "rubber" or lum < 0.035; run(q, flat_(ow), **{**(dict(rough=0.82, dust=0.6, flat=0.2, wear=0, grime=0.6) if key in TYRE else dict(rough=0.8, dust=0.70, flat=0.34, wear=0 if dark else 0.7, grime=1.0)), **ow})
            q = ~wk & ~tk & ~done_
            if q.any(): air.update(oc); run(q, flat_(air), **{**air, **(dict(dust=air["dust"] * 0.35) if ink[k][q].all() else {})})
        else:
            lum = m.setdefault("lum", float((src @ np.array([0.2126, 0.7152, 0.0722], np.float32)).mean())); col[k], rg[k], mt[k], hh[k] = air_paint(src, O[k], bev[k], ao[k], px=mpp[k], line=0.6 if lum > 0.02 else 0.0)
            if kc == "rubber" or lum < 0.02: rg[k] = 0.75; mt[k] = 0
            elif kc == "metal": rg[k] = 0.4; mt[k] = 0.6
            if "front" in oa: q = k[cen[t[k], 2] < oa["front"]]; col[q] = (0.012, 0.018, 0.024); rg[q] = 0.08; mt[q] = 0.0; hh[q] = 0
    if key == "ztz99a2":      # 和微电影里的 99A 一样：炮塔两侧车号、军徽
        z = O[:, 2]; yv = O[:, 1]; nx = nn[:, 0]; out_ = np.abs(O[:, 0]) > 1.33; k = np.where(np.array([x == "Turret" for x in gu])[gid[t]])[0]; n2 = noise(O[k], 34, 4, 0.65); d = clipimg(number("101"), (yv[k] + 0.859) * np.sign(nx[k]) / 0.92 + 0.5, (z[k] - 2.02) / 0.36 + 0.5); f = d[:, 3] * out_[k] * ss(np.abs(nx[k]), 0.55, 0.7) * ss(n2, 0.26, 0.42, 0.25, 0.95) * 0.85; col[k] = mix(f, col[k], (0.72, 0.70, 0.64));      # 军徽：原模型两侧各有一枚（A07 红、D0 黄），不再另印——印上去和它错开，成了重影（用户 12-29「99a的那个图标有bug」）
    g_ = col @ np.array([0.2126, 0.7152, 0.0722], np.float32); tn = TONE["veh" if veh else "heli" if heli else "jet"]; col = np.maximum(g_[:, None] + (col - g_[:, None]) * tn[0], 0) * tn[1]
    # 游戏里没有间接光的明暗：遮蔽乘进颜色（暗处略偏暖）
    f = 0.22 + 0.78 * ao ** (0.9 if veh else 0.7); col = col * f[:, None] ** np.array([0.96, 1.0, 1.04], np.float32)
    # 原模型自带的法线贴图（焊缝、螺栓、板缝）；没有的：颜色贴图里画出来的细缝、螺栓按深浅还原成凹凸（中值滤波减掉大块颜色，迷彩的边不算）
    pn = np.zeros((len(t), 3), np.float32) if veh else None
    if veh:
        e1_, e2_ = P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]; d1_, d2_ = UV[:, 1] - UV[:, 0], UV[:, 2] - UV[:, 0]; dt_ = d1_[:, 0] * d2_[:, 1] - d2_[:, 0] * d1_[:, 1]; dt_ = np.where(np.abs(dt_) < 1e-14, np.inf, dt_)[:, None]; Tu = (e1_ * d2_[:, 1:] - e2_ * d1_[:, 1:]) / dt_; Tv = -(e2_ * d1_[:, :1] - e1_ * d2_[:, :1]) / dt_; nz_ = lambda v: v / (np.linalg.norm(v, axis=1, keepdims=True) + 1e-12); Tu, Tv = nz_(Tu).astype(np.float32), nz_(Tv).astype(np.float32); area = lambda q: np.abs((q[:, 1, 0] - q[:, 0, 0]) * (q[:, 2, 1] - q[:, 0, 1]) - (q[:, 2, 0] - q[:, 0, 0]) * (q[:, 1, 1] - q[:, 0, 1])); nn_ = 0
        for i in np.unique(mi):
            m = mats[i]; tx = m.get("nm"); k0 = np.where(mi == i)[0]; amp = 1.0
            if tx is None and m["tex"] is not None:
                a = m["tex"].m[0][..., :3]; ht, wt = a.shape[:2]
                if min(ht, wt) < 256: continue
                l_ = np.log(np.maximum(a @ np.array([0.2126, 0.7152, 0.0722], np.float32), 0) * gain + 0.012); b8 = np.clip((l_ + 4.5) / 4.6 * 255, 0, 255).astype(np.uint8); ks = max(5, int(round(max(ht, wt) / 1024 * 11)) | 1); th = l_ - cv2.medianBlur(b8, min(ks, 31)).astype(np.float32) / 255 * 4.6 + 4.5; th = cv2.GaussianBlur(np.clip(th, -0.7, 0.45), (0, 0), 0.7 * max(ht, wt) / 1024); gy, gx = np.gradient(np.pad(th, 2, mode="wrap")); kk_ = 0.85 * max(ht, wt) / 1024; tx = Tex(np.stack([-gx[2:-2, 2:-2], gy[2:-2, 2:-2]], -1).astype(np.float32) * kk_)
            elif tx is None: continue
            else: nn_ += 1; ht, wt = tx.m[0].shape[:2]; amp = 1.15
            tu, ti = np.unique(t[k0], return_inverse=True); rf = np.sqrt(area(UV[tu] * np.array([wt, ht])) / np.maximum(area(T2[tu]), 1e-9)); lv = np.clip(np.floor(np.log2(np.maximum(rf, 1)) + 0.4), 0, max(len(tx.m) - 3, 0)).astype(np.int8)[ti]
            for l_ in np.unique(lv):
                q = np.where(lv == l_)[0]
                for j in range(0, len(q), 600000): k = k0[q[j:j + 600000]]; a = sample(tx.m[l_].astype(np.float32), u0[k]) * amp; z = np.sqrt(np.clip(1 - (a ** 2).sum(1), 0.12, 1)); pn[k] = (Tu[t[k]] * a[:, :1] + Tv[t[k]] * a[:, 1:2]) / z[:, None]
        flp = fl[t]; pn[~np.isfinite(pn).all(1)] = 0; log(f"细节法线：{nn_} 个材质用原模型的法线贴图")
    # 法线：棱边倒圆 + 漆面细起伏（切线空间，x 向右、y 向上）
    Hm = np.zeros((size, size), np.float32); Hm[mask] = hh; gy, gx = np.gradient(Hm); gx, gy = gx[mask], gy[mask]; inn = cv2.erode(mask.astype(np.uint8), np.ones((3, 3), np.uint8))[mask] > 0; kb = 0.10 if veh else 0.35; Nt = np.empty((len(t), 3), np.float32); av_ = n[sharp[:, 0]] + n[sharp[:, 2]]; av_ /= np.linalg.norm(av_, axis=1, keepdims=True) + 1e-9
    for j in range(0, len(t), 600000):
        z = slice(j, j + 600000); c_ = ct[z]; ang = Rr[ai[c_]]; U = uu[c_] * ang[:, :1] + vv[c_] * ang[:, 1:]; Vv = -uu[c_] * ang[:, 1:] + vv[c_] * ang[:, :1]; e_ = ei[z]; k = (bev[z] > 0) & same[z]; q = nn[z].astype(np.float64); nb_ = q.copy() if pn is None else q + pn[z]; nb_[k] += (av_[e_[k]] - n[sharp[e_[k], 0]]) * (bev[z][k] * 0.8)[:, None]
        tx_ = U - q * (U * q).sum(1, keepdims=True); tx_ /= np.linalg.norm(tx_, axis=1, keepdims=True) + 1e-9; ty_ = np.cross(q, tx_); sg = (ty_ * Vv).sum(1, keepdims=True); ty_ *= np.where(sg < 0, -1, 1); w_ = np.stack([(nb_ * tx_).sum(1) - gx[z] * kb * inn[z], (nb_ * ty_).sum(1) + gy[z] * kb * inn[z], (nb_ * q).sum(1)], 1); Nt[z] = w_ / (np.linalg.norm(w_, axis=1, keepdims=True) + 1e-9)
    # 空白处用最近的像素填满（缩小显示时不渗出别的颜色）
    _, lb = cv2.distanceTransformWithLabels((~mask).astype(np.uint8), cv2.DIST_L2, 3, labelType=cv2.DIST_LABEL_PIXEL); L = np.zeros(lb.max() + 1, np.int64); L[lb[mask]] = np.arange(len(t)); fi = L[lb]; to8 = lambda a: (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8); maps = dict(c=to8(lin2srgb(col))[fi], n=to8(Nt * 0.5 + 0.5)[fi], r=to8(rg)[fi], m=to8(mt)[fi]); log(f"完成，{time.time() - t0:.1f}s")
    return dict(kind=kind, key=key, info=info, B=B, T=T, bi=bi, P=P, CN=CN, dup=dup, UV=T2 / size, maps=maps, mats=mats, size=size, col=np.bincount(t, minlength=NT), colsum=np.stack([np.bincount(t, col[:, i], NT) for i in range(3)], 1), own=own, area=A, trk=trk)

# ---------------------------------------------------------------- 存
def glb(r, path, maps=None):
    """写 GLB：块名不变；maps = 图集文件名前缀时把贴图装进去（手工导入用），不给就只有几何（贴图另传）"""
    J = dict(asset=dict(version="2.0", generator="filmtex"), scene=0, scenes=[dict(nodes=[])], nodes=[], meshes=[], materials=[], accessors=[], bufferViews=[], buffers=[]); bn = bytearray()
    def view(b, **kw):
        while len(bn) % 4: bn.append(0)
        J["bufferViews"].append(dict(buffer=0, byteOffset=len(bn), byteLength=len(b), **kw)); bn.extend(b); return len(J["bufferViews"]) - 1
    def acc(a, ty, ct, **kw): J["accessors"].append(dict(bufferView=view(a.tobytes()), componentType=ct, count=len(a), type=ty, **kw)); return len(J["accessors"]) - 1
    J["materials"].append(dict(name=r["key"] + "_film", pbrMetallicRoughness=dict(baseColorFactor=[1, 1, 1, 1], metallicFactor=1 if maps else 0, roughnessFactor=1 if maps else 0.75)))
    if maps:
        J["images"] = []; J["textures"] = []; J["samplers"] = [dict(magFilter=9729, minFilter=9987)]
        def img(b, mime): J["images"].append(dict(bufferView=view(b), mimeType=mime)); J["textures"].append(dict(source=len(J["images"]) - 1, sampler=0)); return dict(index=len(J["textures"]) - 1)
        q = r["maps"]; mr = np.stack([q["m"], q["r"], np.full_like(q["r"], 255)], -1); J["materials"][0]["pbrMetallicRoughness"].update(baseColorTexture=img(open(maps + "c.jpg", "rb").read(), "image/jpeg"), metallicRoughnessTexture=img(cv2.imencode(".jpg", mr, [cv2.IMWRITE_JPEG_QUALITY, 92])[1].tobytes(), "image/jpeg")); J["materials"][0]["normalTexture"] = img(open(maps + "n.jpg", "rb").read(), "image/jpeg")
    mm = {}
    def add(name, P, N, UV, mat):
        X = np.concatenate([P.reshape(-1, 3), N.reshape(-1, 3), UV.reshape(-1, 2)], 1).astype(np.float32); u, i = np.unique(np.round(X, 5), axis=0, return_inverse=True); V = u[:, :3].astype(np.float32); at = dict(POSITION=acc(V, "VEC3", 5126, min=V.min(0).tolist(), max=V.max(0).tolist()), NORMAL=acc((u[:, 3:6] / (np.linalg.norm(u[:, 3:6], axis=1, keepdims=True) + 1e-9)).astype(np.float32), "VEC3", 5126), TEXCOORD_0=acc(u[:, 6:8].astype(np.float32), "VEC2", 5126)); J["meshes"].append(dict(name=name, primitives=[dict(attributes=at, indices=acc(i.reshape(-1).astype(np.uint32), "SCALAR", 5125), material=mat)])); J["nodes"].append(dict(name=name, mesh=len(J["meshes"]) - 1)); J["scenes"][0]["nodes"].append(len(J["nodes"]) - 1); return len(V)
    ti = 0; big = 0
    for b in r["B"]:
        if b["tex"]:
            k = np.where(r["bi"] == ti)[0]; ti += 1; q = k[r["dup"][k]][:max(0, 19990 - len(k))]; j = lambda X, s=1: np.concatenate([X[k], s * X[q][:, ::-1]]); assert len(k) <= 20000, (b["name"], len(k)); big = max(big, add(b["name"], j(r["P"]), j(r["CN"], -1), j(r["UV"]), 0)); continue
        m = r["mats"][b["mat"]]
        if m["tex"] is not None: m = dict(m, tex=None, rgb=np.asarray(m["rgb"]) * sample(m["tex"].m[0][..., :3].astype(np.float32), b["UV"].reshape(-1, 2)).mean(0))
        key = (tuple(np.round(m["rgb"], 4)), round(m["alpha"], 2))
        if key not in mm: J["materials"].append(dict(name=re.sub(r"\W", "_", m["name"]) or "flat", pbrMetallicRoughness=dict(baseColorFactor=[*map(float, m["rgb"]), float(m["alpha"])], metallicFactor=0, roughnessFactor=0.8), **(dict(alphaMode="BLEND") if m["alpha"] < 0.99 else {}))); mm[key] = len(J["materials"]) - 1
        P = b["P"]; W, i = weld(P.reshape(-1, 3), 0.004); F = i.reshape(-1, 3); fn, fa = fnormal(W, F); ok = fa > 1e-9; add(b["name"], P[ok], corner_normals(F[ok], fn[ok], fa[ok], len(W), 38), b["UV"][ok], mm[key])
    while len(bn) % 4: bn.append(0)
    J["buffers"].append(dict(byteLength=len(bn))); js = json.dumps(J, separators=(",", ":")).encode(); js += b" " * (-len(js) % 4); open(path, "wb").write(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(bn)) + struct.pack("<II", len(js), 0x4E4F534A) + js + struct.pack("<II", len(bn), 0x004E4942) + bytes(bn)); return big
def tints(r):
    """每块 → 平均颜色（sRGB 0..255）、有没有贴图：贴图没出来、远处的简化模型用这个颜色"""
    q = {}; cnt, cs = r["col"][r["own"]], r["colsum"][r["own"]]; ti = 0
    for b in r["B"]:
        if b["tex"]:
            k = r["bi"] == ti; ti += 1; ok = k & (cnt > 0)
            if not ok.any(): c = np.array([0.1, 0.09, 0.07])
            else: w = r["area"][ok]; c = (cs[ok] / cnt[ok][:, None] * w[:, None]).sum(0) / w.sum()
            q[b["name"]] = dict(c=(lin2srgb(np.maximum(c, 0)) * 255).round().astype(int).tolist(), t=1, **(dict(k=1) if r["trk"][k].mean() > 0.6 else {}))
        else: m = r["mats"][b["mat"]]; c = np.asarray(m["rgb"]) * (sample(m["tex"].m[0][..., :3].astype(np.float32), b["UV"].reshape(-1, 2)).mean(0) if m["tex"] is not None else 1); q[b["name"]] = dict(c=(lin2srgb(np.maximum(c, 0)) * 255).round().astype(int).clip(0, 255).tolist(), t=0)
    return q
def save(r, log=print, name=None):
    d = f"{OUT}/{r['kind']}_{name or r['key']}"; os.makedirs(d, exist_ok=True); m = r["maps"]; half = lambda a, k: a if a.shape[0] // k < 1024 else cv2.resize(a, None, fx=1 / k, fy=1 / k, interpolation=cv2.INTER_AREA); k = 2 if r["size"] > 2048 else 1; m["n"], m["r"], m["m"] = half(m["n"], k), half(m["r"], k), half(m["m"], k * 2); J = [cv2.IMWRITE_JPEG_QUALITY, 95, cv2.IMWRITE_JPEG_SAMPLING_FACTOR, cv2.IMWRITE_JPEG_SAMPLING_FACTOR_444]
    cv2.imwrite(d + "/c.jpg", m["c"][..., ::-1], J); cv2.imwrite(d + "/n.jpg", m["n"][..., ::-1], J); cv2.imwrite(d + "/r.jpg", m["r"], J); cv2.imwrite(d + "/m.jpg", m["m"], J); v = glb(r, d + "/model.glb"); json.dump(tints(r), open(d + "/parts.json", "w")); sz = {f: os.path.getsize(d + "/" + f) // 1024 for f in sorted(os.listdir(d))}; log(f"{r['kind']}/{r['key']}：{len(r['P'])} 面，一块最多 {v} 顶点，KB {sz}"); return d
if __name__ == "__main__":
    o = dict(a.split("=") for a in sys.argv[1:] if "=" in a)
    for a in [a for a in sys.argv[1:] if "=" not in a]:
        kind, key = a.split("/"); q = lambda *x: print(a, *x, flush=True)
        try: src, skin = SAME.get(key, (key, None)); save(bake(kind, src, int(o.get("size", 2048)), q, skin), q, key)
        except Exception as ex: import traceback; print("!!", a, repr(ex)); traceback.print_exc(); 
