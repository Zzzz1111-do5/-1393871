"""给地面载具装细节：焊缝、螺栓、把手、拖缆、工具、灯、备件……零件在 vehkit.py（所有车共用一份），这里只记「哪个零件、装在哪、什么颜色」。
  python vehdet.py view m2a3 输出.jpg [views=top,right w=1100 box=x0,x1,y0,y1,z0,z1 hide=Turret det=1]     带刻度的彩色视图（米；x 右、y 上、z 前为负）
  python vehdet.py make m2a3 …          算好每辆车的摆法 → models/det/<型号>.json（vehart.py 打包时带上）
每辆车装什么在 vehdet_cars.py。坐标：米，和模型一样 x 右、y 上、z 前为负。"""
import json, math, os, re, sys, numpy as np, numba as nb, cv2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import embed as e, vehkit as vk
from kittex import REG, PAINT, N as TEX
S = 1/2.8; ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."); OUT = os.path.join(ROOT, "models", "det"); FT = os.environ.get("FILMTEX", "/tmp/filmtex")
U = vk.U
@nb.njit(cache=True)
def ras3(X, Y, Z, off, I, B, zb):
    H, W = zb.shape
    for i in range(X.shape[0]):
        x0, x1, x2 = X[i]; y0, y1, y2 = Y[i]; d = (x1-x0)*(y2-y0)-(x2-x0)*(y1-y0)
        if abs(d) < 1e-9: continue
        for y in range(max(0, int(min(y0, y1, y2))), min(H-1, int(max(y0, y1, y2))+1)+1):
            for x in range(max(0, int(min(x0, x1, x2))), min(W-1, int(max(x0, x1, x2))+1)+1):
                a = ((x1-x)*(y2-y)-(x2-x)*(y1-y))/d; b = ((x2-x)*(y0-y)-(x0-x)*(y2-y))/d; c = 1-a-b
                if a < -1e-4 or b < -1e-4 or c < -1e-4: continue
                z = a*Z[i, 0]+b*Z[i, 1]+c*Z[i, 2]
                if z > zb[y, x]: zb[y, x] = z; I[y, x] = i+off; B[y, x, 0] = a; B[y, x, 1] = b
class Rays3:
    def __init__(s, T):
        from embreex import rtcore_scene as r, mesh_construction as m
        s.s = r.EmbreeScene(); s.n = len(T)
        if s.n: s.m = m.TriangleMesh(s.s, np.ascontiguousarray(T, np.float32))
    def hit(s, o, d, far=1e3):
        """→ 距离（没撞上是 inf）、第几个三角形"""
        o, d = np.atleast_2d(np.asarray(o, np.float32)), np.atleast_2d(np.asarray(d, np.float32))
        if not s.n: return np.full(len(o), np.inf), np.full(len(o), -1)
        r = s.s.run(np.ascontiguousarray(o), np.ascontiguousarray(d), dists=np.full(len(o), far, np.float32), query="INTERSECT", output=True); t = r["tfar"].astype(float); k = r["primID"].astype(int); bad = k < 0; t[bad] = np.inf; return t, k
_gl = {}
class Car:
    def __init__(s, key, log=print, tex=True):
        import vehart as va
        va.SRC = FT; s.key = key; s.log = log; info, G, P, N, UV, g, n, A = va.gather("veh", key, lambda *a: None); s.info = info; s.P = P*S; s.N = N; s.UV = UV; s.n = n; s.A = A*S*S; s.G = G
        s.g = np.array(["Trk" if q["trk"] else q["g"] for q in G])[g]; s.k = np.array([q["k"] or "" for q in G])[g]; s.flat = np.array([q["flat"] for q in G])[g]; s.gc = np.array([q["col"] for q in G], float)[g]; s.items = []; s.lines = []; s.R = {}; s.b = "Body"; s.warn = []; s.noweld = []
        if tex: d = f"{FT}/veh_{key}"; c = cv2.imread(d+"/c.jpg"); s.tex = e.srgb2lin(cv2.resize(c, (2048, 2048), interpolation=cv2.INTER_AREA)[..., ::-1].astype(np.float32)/255) if c is not None else None
        s.lo, s.hi = s.P.reshape(-1, 3).min(0), s.P.reshape(-1, 3).max(0)
    # ---------------------------------------------------------------- 找表面
    def sel(s, body): return np.where((np.char.startswith(s.g.astype(str), body) if body.endswith("*") is False and body == "Rws" else s.g == body) & ~np.isin(s.k, ["era", "glass"]))[0]
    def rays(s, body):
        if body not in s.R: ix = s.sel(body) if body != "*" else np.where(~np.isin(s.k, ["era"]))[0]; s.R[body] = (Rays3(s.P[ix]), ix)
        return s.R[body]
    def cast(s, o, d, body, far=1e3):
        R, ix = s.rays(body); t, k = R.hit(o, d, far); o, d = np.atleast_2d(np.asarray(o, float)), np.atleast_2d(np.asarray(d, float)); i = np.where(k >= 0, ix[np.maximum(k, 0)] if len(ix) else -1, -1); p = o+d*np.where(np.isfinite(t), t, 0)[:, None]; n = s.n[i]*np.where((s.n[i]*d).sum(1) > 0, -1, 1)[:, None]; return p, n, i, np.isfinite(t)
    # 从某一面打过去：T(x, z) 顶上、L(z, y) 左侧 x<0、Rr(z, y) 右侧、F(x, y) 车头、Bk(x, y) 车尾、P_(点, 方向) 任意
    def T(s, x, z, y=None): return ((x, 9.0 if y is None else y, z), (0, -1, 0))
    def L(s, z, y, x=None): return ((-9.0 if x is None else x, y, z), (1, 0, 0))
    def Rr(s, z, y, x=None): return ((9.0 if x is None else x, y, z), (-1, 0, 0))
    def F(s, x, y, z=None): return ((x, y, -14.0 if z is None else z), (0, 0, 1))
    def Bk(s, x, y, z=None): return ((x, y, 14.0 if z is None else z), (0, 0, -1))
    AX = dict(x=(1, 0, 0), y=(0, 1, 0), z=(0, 0, 1)); AX.update({"-"+k: tuple(-np.array(v)) for k, v in list(AX.items())})
    def put(s, kit, at, along="x", g=None, up=None, lift=0.0, yaw=0.0, sc=1.0, tint=None, sit=True, sym=False, tol=.05, quiet=False):
        """装一个零件。at：上面那几个函数给的（起点, 方向）；along：零件的长边朝哪；up：不照表面、硬给一个朝外的方向；lift 离表面多高；sym 左右各一个"""
        o, d = (np.asarray(v, float) for v in at); g = g or s.b; p, n, i, ok = s.cast(o, d, g)
        if not ok[0]: s.warn.append(f"{kit} 打空了 {np.round(o, 2)} {g}"); return None
        p, n = p[0], n[0]; a = np.asarray(s.AX[along] if isinstance(along, str) else along, float); y = U(np.asarray(up, float)) if up is not None else n; R = vk.frame(y, a); ext = s.ext(kit)*sc; sup = 1.0
        if sit:
            u, v = np.meshgrid(np.linspace(ext[0, 0]*.85, ext[1, 0]*.85, 5), np.linspace(ext[0, 2]*.85, ext[1, 2]*.85, 5)); q = p+(R[:, 0][None]*u.reshape(-1, 1)+R[:, 2][None]*v.reshape(-1, 1))+R[:, 1]*.25; h, hn, hi, hk = s.cast(q, np.tile(-R[:, 1], (25, 1)), g, .5); r = ((h-p)@R[:, 1]); near = hk & (np.abs(r) < tol); sup = near.mean()
            if up is None and near.sum() >= 6:
                Q = h[near]; c = Q.mean(0); w = np.linalg.svd(Q-c)[2][2]; w = w if w@y > 0 else -w
                if w@y > .90: y = w; R = vk.frame(y, a); p = p+y*((c-p)@y)      # 贴着这一片的平均面
            elif near.sum() >= 3: p = p+y*np.median(r[near])
            if sup < .55 and not quiet: s.warn.append(f"{kit} 底下有 {100*(1-sup):.0f}% 悬空 {np.round(p, 2)} {g}")
        if yaw: R = R@vk.rot([0, 1, 0], yaw)
        it = dict(k=kit, g=g, p=p+R[:, 1]*lift, R=R, s=sc, t=tint); s.items.append(it)
        if sym:      # 另一边：位置镜像、重新贴表面
            o2, d2 = o*[-1, 1, 1], d*[-1, 1, 1]; a2 = a*[-1, 1, 1] if abs(a[0]) < .99 else a; s.put(kit, (o2, d2), a2, g, None if up is None else np.asarray(up, float)*[-1, 1, 1], lift, -yaw, sc, tint, sit, False, tol, quiet)
        return it
    def at(s, kit, p, y=(0, 1, 0), x="x", g=None, sc=1.0, tint=None, yaw=0.0, sym=False):
        """直接给位置（零件底面中心）和朝向，不贴表面"""
        a = np.asarray(s.AX[x] if isinstance(x, str) else x, float); R = vk.frame(np.asarray(s.AX[y] if isinstance(y, str) else y, float), a); R = R@vk.rot([0, 1, 0], yaw) if yaw else R; s.items.append(dict(k=kit, g=g or s.b, p=np.asarray(p, float), R=R, s=sc, t=tint))
        if sym: s.at(kit, np.asarray(p, float)*[-1, 1, 1], np.asarray(s.AX[y] if isinstance(y, str) else y, float)*[-1, 1, 1], a*[-1, 1, 1] if abs(a[0]) < .99 else a, g, sc, tint, -yaw)
    def ring(s, kit, at, r, n, g=None, a0=0.0, along=None, **kw):
        """绕着打中的那一点摆一圈（舱口螺栓）"""
        o, d = (np.asarray(v, float) for v in at); u = vk.frame(-d); out = []
        for i in range(n): t = a0+2*np.pi*i/n; out.append(s.put(kit, (o+u[:, 0]*r*math.cos(t)+u[:, 2]*r*math.sin(t), d), u[:, 0]*-math.sin(t)+u[:, 2]*math.cos(t) if along == "tan" else "x", g=g, **{"sit": False, "quiet": True, **kw}))
        return out
    def big(s, i): x = np.ptp(s.ext(i["k"]), axis=0)*i["s"]; return float(np.sort(x)[1])      # 第二长的那一边：杆子、把手算小件
    def ext(s, kit): P = vk.get(kit)[0].reshape(-1, 3); return np.stack([P.min(0), P.max(0)])
    def row(s, kit, a, b, n=None, pitch=None, **kw):
        """从 a 到 b 等距摆一排"""
        (oa, da), (ob, db) = a, b; oa, ob = np.asarray(oa, float), np.asarray(ob, float); L = np.linalg.norm(ob-oa); n = n or max(2, int(round(L/pitch))+1); return [s.put(kit, (oa+(ob-oa)*t, da), **{"quiet": True, "sit": False, **kw}) for t in np.linspace(0, 1, n)]
    def line(s, kind, pts, g=None, r=.007, close=False, tint=None, nrm=None): s.lines.append(dict(k=kind, g=g or s.b, p=np.asarray(pts, float), n=None if nrm is None else np.asarray(nrm, float), r=r, c=close, t=tint))
    def snap(s, ats, g=None, off=.0, step=.05, curve=True):
        """几个控制点（起点, 方向）连成贴着表面走的线 → 点、法线"""
        g = g or s.b; A = [(np.asarray(o, float), np.asarray(d, float)) for o, d in ats]; O = np.array([a for a, _ in A]); D = np.array([d for _, d in A]); m = len(A); q = [0.]
        for i in range(1, m): q.append(q[-1]+np.linalg.norm(O[i]-O[i-1]))
        q = np.array(q); k = max(3, int(q[-1]/step)); t = np.linspace(0, q[-1], k); from scipy.interpolate import PchipInterpolator, interp1d
        f = PchipInterpolator(q, O) if curve and m > 2 else interp1d(q, O, axis=0); fd = interp1d(q, D, axis=0); o = f(t); d = fd(t); d /= np.linalg.norm(d, axis=1, keepdims=True); p, n, i, ok = s.cast(o, d, g)
        if not ok.all(): s.warn.append(f"线有 {(~ok).sum()}/{len(ok)} 点打空 {np.round(O[0], 2)}")
        return p[ok]+n[ok]*off, n[ok]
    def cable(s, ats, g=None, r=.013, clamps=None, eyes=(True, True), step=.045, mat="cable", smooth=3, clampkit="cableclamp"):
        """拖缆：贴着表面走，两头带索眼，隔一段一个卡子"""
        p, n = s.snap(ats, g, r, step)
        if len(p) < 4: return
        lift = np.array([(p[i]-(p[max(i-1, 0)]+p[min(i+1, len(p)-1)])/2)@n[i] for i in range(len(p))])
        for _ in range(smooth):      # 钢缆拐不了硬弯：凹进去的地方拉平，只许往外抬
            q = p.copy(); q[1:-1] = (p[:-2]+2*p[1:-1]+p[2:])/4; up = ((q-p)*n).sum(1, keepdims=True); p = p+(q-p)-n*np.minimum(up, 0)
        s.lines.append(dict(k=mat, g=g or s.b, p=p, n=n, r=r, c=False, t=None))
        for w, i, j in ((0, 0, 1), (1, -1, -2)):
            if eyes[w]: a = U(p[i]-p[j]); R = vk.frame(n[i], a); s.items.append(dict(k="cableeye", g=g or s.b, p=p[i]-R[:, 1]*r-a*.088, R=R, s=1.0, t=None))
        L = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
        for t in (clamps if clamps is not None else np.arange(.25, L[-1]-.15, .70)):
            i = int(np.clip(np.searchsorted(L, t), 1, len(p)-2)); a = U(p[i+1]-p[i-1]); R = vk.frame(n[i], a); s.items.append(dict(k=clampkit, g=g or s.b, p=p[i]-R[:, 1]*(r+.004), R=R, s=1.0 if clampkit != "cableclamp" else max(.75, r/.018), t=None))
    # ---------------------------------------------------------------- 焊缝：两块板相交、相接的线
    def welds(s, body=None, minlen=.14, r=.0075, ang=(24, 158), small=.16, box=None, maxlen=80.0, inflate=.004, skip=None):
        body = body or s.b; ix = np.where((s.g == body) & ~np.isin(s.k, ["era", "erag", "glass"]) & ~s.flat)[0]; P = s.P[ix]; q = np.round(P.reshape(-1, 3)/.0015).astype(np.int64); _, fi, F = np.unique(q, axis=0, return_index=True, return_inverse=True); F = F.reshape(-1, 3); V = P.reshape(-1, 3)[fi]; n = s.n[ix]; A = s.A[ix]; from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components as cco
        ed = np.concatenate([F[:, :2], F[:, 1:]]); nc, cl = cco(coo_matrix((np.ones(len(ed), np.int8), (ed[:, 0], ed[:, 1])), shape=(len(V), len(V))), directed=False); fc = cl[F[:, 0]]; lo = np.full((nc, 3), 9e9); hi = -lo; np.minimum.at(lo, cl, V); np.maximum.at(hi, cl, V); big = np.linalg.norm(hi-lo, axis=1); vn = np.zeros_like(V); [np.add.at(vn, F[:, j], n*A[:, None]) for j in range(3)]; vn /= np.linalg.norm(vn, axis=1, keepdims=True)+1e-12; W = V+vn*inflate; R = Rays3(W[F])
        # 每条棱 → 两边的面
        E = np.stack([F, F[:, [1, 2, 0]]], -1).reshape(-1, 2); so = np.sort(E, 1); key = so[:, 0]*len(V)+so[:, 1]; u, inv = np.unique(key, return_inverse=True); fidx = np.repeat(np.arange(len(F)), 3); a0, a1 = u//len(V), u % len(V); o = np.argsort(inv, kind="stable"); st = np.searchsorted(inv[o], np.arange(len(u)+1)); f1 = fidx[o[st[:-1]]]; f2 = np.where(np.diff(st) > 1, fidx[o[np.minimum(st[:-1]+1, len(o)-1)]], -1)
        X, Y = W[a0], W[a1]; d = Y-X; L = np.linalg.norm(d, axis=1); ok = L > 1e-4; d[ok] /= L[ok][:, None]; pts = {}; pid = []; pair = {}; cur = np.where(ok)[0]; off = np.full(len(cur), 1e-5)
        for _ in range(5):
            if not len(cur): break
            t, k = R.hit(X[cur]+d[cur]*off[:, None], d[cur], 1e3); tt = t+off; g = np.isfinite(t) & (tt < L[cur]-1e-5); cur, off, k = cur[g], tt[g], k[g]
            for c_, t_, k_ in zip(cur, off, k):
                if k_ in (f1[c_], f2[c_]) or a0[c_] in F[k_] or a1[c_] in F[k_]: continue
                j = len(pid); pid.append((X[c_]+d[c_]*t_, c_, k_))
                for f in (f1[c_], f2[c_]):
                    if f >= 0 and fc[f] != fc[k_] or f >= 0 and True: pair.setdefault((min(f, k_), max(f, k_)), []).append(j)
            off = off+2e-4
        seg = []
        for (fa, fb), l in pair.items():
            if len(l) < 2: continue
            c = float(n[fa]@n[fb]); an = math.degrees(math.acos(np.clip(c, -1, 1)))
            if not ang[0] < an < ang[1] or big[fc[fa]] < small or big[fc[fb]] < small: continue
            Q = np.array([pid[j][0] for j in l]); i = int(np.argmax(np.linalg.norm(Q-Q[0], axis=1))); m = U(n[fa]+n[fb])
            if np.linalg.norm(Q[i]-Q[0]) > .002: seg.append((l[0], l[i], m, fa, fb))
        # 同一件里自己折进去的棱（两块大板拼成的凹角）
        g = f2 >= 0; c = np.einsum("ij,ij->i", n[f1[g]], n[np.maximum(f2[g], 0)]); an = np.degrees(np.arccos(np.clip(c, -1, 1))); ii = np.where(g)[0]; opp = np.array([[v for v in F[f] if v not in (a0[k_], a1[k_])][0] if len(set(F[f])-{a0[k_], a1[k_]}) else a0[k_] for k_, f in zip(ii, f2[ii])]) if len(ii) else np.zeros(0, int); conc = ((V[opp]-V[a0[ii]])*n[f1[ii]]).sum(1) > 5e-4; pick = ii[(an > 30) & (an < 150) & conc & (L[ii] > .05)]; ar = np.bincount(np.arange(len(F)), A)
        for k_ in pick:
            if min(big[fc[f1[k_]]], big[fc[f2[k_]]]) < .5: continue
            j = len(pid); pid.append((V[a0[k_]], -1, -a0[k_]-10)); pid.append((V[a1[k_]], -1, -a1[k_]-10)); seg.append((j, j+1, U(n[f1[k_]]+n[f2[k_]]), f1[k_], f2[k_]))
        if not seg: return 0
        # 端点并起来，连成长线
        C = np.array([p for p, _, _ in pid]); ends = np.array([[a, b] for a, b, *_ in seg]); M = np.array([m for _, _, m, *_ in seg]); q = np.round(C/.004).astype(np.int64); _, w = np.unique(q, axis=0, return_inverse=True); w = w.reshape(-1); ends = w[ends]; pos = np.zeros((w.max()+1, 3)); pos[w] = C; keep = ends[:, 0] != ends[:, 1]; ends, M = ends[keep], M[keep]; kk = np.unique(np.sort(ends, 1), axis=0, return_index=True)[1]; ends, M = ends[kk], M[kk]
        mid = pos[ends].mean(1); al, bl = s.rays("*"); free = np.zeros(len(mid)); rng = np.random.default_rng(2); B1 = np.cross(M, np.where(np.abs(M[:, :1]) < .8, [[1., 0, 0]], [[0, 1., 0]])); B1 /= np.linalg.norm(B1, axis=1, keepdims=True); B2 = np.cross(M, B1); m_ = 10
        for a in range(m_): th, ph = math.acos(1-.55*(a+.5)/m_), a*2.39996; dv = M*math.cos(th)+(B1*math.cos(ph)+B2*math.sin(ph))*math.sin(th); t, _ = al.hit(mid+M*.010, dv, 1.2); free += ~np.isfinite(t)
        vis = free >= 4
        if box is not None: vis &= ((mid > [box[0], box[2], box[4]]) & (mid < [box[1], box[3], box[5]])).all(1)
        for b in s.noweld+(skip or []): vis &= ~((mid > [b[0], b[2], b[4]]) & (mid < [b[1], b[3], b[5]])).all(1)
        ends, M = ends[vis], M[vis]; adj = {}
        for i, (a, b) in enumerate(ends): adj.setdefault(a, []).append(i); adj.setdefault(b, []).append(i)
        used = np.zeros(len(ends), bool); ch = []
        def walk(i, a):
            v = [a]; nn = []
            while True:
                used[i] = True; b = ends[i][0] if ends[i][1] == v[-1] else ends[i][1]; nn.append(M[i]); d0 = U(pos[b]-pos[v[-1]]); v.append(b); best = None
                for j in adj[b]:
                    if not used[j]: c = ends[j][0] if ends[j][1] == b else ends[j][1]; dt = U(pos[c]-pos[b])@d0; best = max(best or (-9,), (dt, j))
                if not best or best[0] < .3: return v, nn
                i = best[1]
        for i in np.argsort([0 if len(adj[a]) != 2 or len(adj[b]) != 2 else 1 for a, b in ends]):
            if used[i]: continue
            a, b = ends[i]; v, nn = walk(i, a)
            if len(adj[a]) >= 2:      # 往另一头接着走
                j = [x for x in adj[a] if not used[x]]
                if j:
                    d0 = U(pos[v[0]]-pos[v[1]]); c = [(U(pos[ends[x][0] if ends[x][1] == a else ends[x][1]]-pos[a])@d0, x) for x in j]; c = max(c)
                    if c[0] > .3: v2, n2 = walk(c[1], a); v, nn = v2[::-1][:-1]+v, n2[::-1]+nn
            ch.append((pos[v], np.array(nn)))
        out = []
        for p, m in ch:
            L_ = np.linalg.norm(np.diff(p, axis=0), axis=1).sum()
            if L_ < minlen: continue
            nv = np.vstack([m[:1], (m[:-1]+m[1:]), m[-1:]]); nv /= np.linalg.norm(nv, axis=1, keepdims=True)+1e-9; p, nv = simp(p, nv, .0025); out.append((L_, p, nv))
        out.sort(key=lambda t: -t[0]); tot = 0; cnt = 0
        for L_, p, nv in out:
            if tot > maxlen: break
            s.lines.append(dict(k="weld", g=body, p=p, n=nv, r=r, c=False, t=None)); tot += L_; cnt += 1
        s.log(f"  {body} 焊缝 {cnt} 条，{tot:.1f} 米（找到 {len(out)} 条）"); return tot
    def panels(s, body=None, thin=.055, lo=.16, hi=1.6, pitch=.115, inset=.020, kit="boltlo", box=None, maxn=260, facing=None):
        """贴在车身上的薄板（检修盖、挡板）：沿边一圈螺栓"""
        body = body or s.b; ix = np.where((s.g == body) & ~np.isin(s.k, ["era", "erag", "glass"]) & ~s.flat)[0]; P = s.P[ix]; l, k = e.comps(P*2.8)[0], None; out = 0; k = l.max()+1 if len(l) else 0; order = np.argsort(l, kind="stable"); st = np.searchsorted(l[order], np.arange(k+1))
        for c in range(k):
            f = order[st[c]:st[c+1]]
            if len(f) < 8: continue
            v = P[f].reshape(-1, 3); nn, aa = s.n[ix[f]], s.A[ix[f]]; j = int(np.argmax(aa)); y = nn[j]; cos = nn@y; top = cos > .996; x0 = P[f[j]]; ee = np.stack([x0[1]-x0[0], x0[2]-x0[1], x0[0]-x0[2]]); L = np.linalg.norm(ee, axis=1); best = None
            for h in range(3):
                if L[h] < 1e-4: continue
                a = ee[h]/L[h]; b = np.cross(a, y); w = np.ptp(v@a), np.ptp(v@b); best = min(best or (9e9,), (w[0]*w[1], h))
            a = ee[best[1]]/L[best[1]]; b = np.cross(a, y); ea, eb, ey = v@a, v@b, v@y; wa, wb, wy = np.ptp(ea), np.ptp(eb), np.ptp(ey)
            if wy > thin or min(wa, wb) < lo or max(wa, wb) > hi or aa[top].sum() < .72*wa*wb: continue
            tp = ey.max(); cen = a*(ea.min()+ea.max())/2+b*(eb.min()+eb.max())/2+y*tp
            if box is not None and not all(box[2*i] <= cen[i] <= box[2*i+1] for i in range(3)): continue
            if facing is not None and y@U(facing) < .5: continue
            t, _ = s.rays("*")[0].hit(cen+y*.01, y, .35)
            if np.isfinite(t[0]): continue
            na, nb_ = max(2, int(round((wa-2*inset)/pitch))+1), max(2, int(round((wb-2*inset)/pitch))+1); q = [(u, v_) for u in np.linspace(-wa/2+inset, wa/2-inset, na) for v_ in (-wb/2+inset, wb/2-inset)]+[(u, v_) for v_ in np.linspace(-wb/2+inset, wb/2-inset, nb_)[1:-1] for u in (-wa/2+inset, wa/2-inset)]
            if out+len(q) > maxn: continue
            for u, v_ in q:
                p = cen+a*u+b*v_; h_, hn, hi_, hk = s.cast(p+y*.03, -y, body, .06)
                if hk[0] and hn[0]@y > .95: s.items.append(dict(k=kit, g=body, p=h_[0], R=vk.frame(y, a)@vk.rot([0, 1, 0], (out*37) % 60), s=1.0, t=None)); out += 1
        s.log(f"  {body} 薄板上的螺栓 {out} 颗"); return out
    # ---------------------------------------------------------------- 颜色
    def color(s, P, n, g, size=None):
        """这个位置车漆的颜色（线性）：往里打一条线取贴图；取一小片的平均。大件（箱子、油桶）取一大片里亮的那些的平均——贴着角落的暗影不算它的漆色"""
        if size is not None and (np.asarray(size) > .22).any():
            big = np.asarray(size) > .22; out = np.zeros((len(P), 3), np.float32); g = np.asarray(g, object); k = np.where(~big)[0]
            if len(k): out[k] = s.color(P[k], n[k], g[k])
            k = np.where(big)[0]; m = 28; rng = np.random.default_rng(4); a = rng.random((len(k), m))*2*np.pi; rr = np.sqrt(rng.random((len(k), m)))*np.clip(np.asarray(size)[k]*1.1, .3, .9)[:, None]; x = np.cross(n[k], np.where(np.abs(n[k][:, 1:2]) < .9, [[0., 1, 0]], [[1., 0, 0]])); x /= np.linalg.norm(x, axis=1, keepdims=True)+1e-9; z = np.cross(x, n[k]); Q = P[k][:, None]+x[:, None]*(rr*np.cos(a))[..., None]+z[:, None]*(rr*np.sin(a))[..., None]+n[k][:, None]*.10; c = s.color(Q.reshape(-1, 3), np.repeat(n[k], m, 0), np.repeat(g[k], m), None).reshape(len(k), m, 3); l = c@np.array([.2126, .7152, .0722]); w = (l >= np.quantile(l, .5, axis=1, keepdims=True))[..., None]; out[k] = (c*w).sum(1)/w.sum(1); return out
        out = np.zeros((len(P), 3), np.float32); cnt = np.zeros(len(P)); J = [(0, 0), (.03, 0), (-.03, 0), (0, .03), (0, -.03)]
        for b in sorted(set(g)):
            k = np.where(np.asarray(g) == b)[0]; x = np.cross(n[k], np.where(np.abs(n[k][:, 1:2]) < .9, [[0., 1, 0]], [[1., 0, 0]])); x /= np.linalg.norm(x, axis=1, keepdims=True)+1e-9; z = np.cross(x, n[k]); R, ix = s.rays(b)
            for a_, b_ in J:
                o = P[k]+x*a_+z*b_+n[k]*.05; t, h = R.hit(o, -n[k], .30); ok = h >= 0; i = ix[h[ok]]; q = o[ok]-n[k][ok]*t[ok][:, None]; T = s.P[i]; v0, v1, v2 = T[:, 1]-T[:, 0], T[:, 2]-T[:, 0], q-T[:, 0]; d00, d01, d11, d20, d21 = (v0*v0).sum(1), (v0*v1).sum(1), (v1*v1).sum(1), (v2*v0).sum(1), (v2*v1).sum(1); den = np.maximum(d00*d11-d01*d01, 1e-14); v = (d11*d20-d01*d21)/den; w = (d00*d21-d01*d20)/den; uv = s.UV[i, 0]*(1-v-w)[:, None]+s.UV[i, 1]*v[:, None]+s.UV[i, 2]*w[:, None]; h_ = s.tex.shape[0]; c = s.tex[np.clip((uv[:, 1]*h_).astype(int), 0, h_-1), np.clip((uv[:, 0]*h_).astype(int), 0, h_-1)]; fl = s.flat[i]; c = np.where(fl[:, None], e.srgb2lin(s.gc[i]/255), c); m = k[ok]; out[m] += c; cnt[m] += 1
        good = cnt > 0; out[good] /= cnt[good][:, None]
        if (~good).any() and good.any(): out[~good] = np.median(out[good], 0)
        return out
    # ---------------------------------------------------------------- 看
    def tri(s):
        """零件和线 → 三角形（米）、法线、贴图坐标、漆面?、颜色（漆面的染色）、组"""
        o = [[], [], [], [], [], []]
        if s.items:
            pc = s.color(np.array([i["p"] for i in s.items]), np.array([i["R"][:, 1] for i in s.items]), [i["g"] for i in s.items], [s.big(i) for i in s.items])
            for i, c in zip(s.items, pc): P, N, T, M = vk.get(i["k"]); R = i["R"]; m = len(P); [a.append(b) for a, b in zip(o, ((P*i["s"])@R.T+i["p"], N@R.T, T, M, np.tile(i["t"] if i["t"] is not None else c, (m, 1)), np.full(m, i["g"], object)))]
        for l in s.lines:
            P, N, T, M, at = strip(l); c = s.color(at, np.repeat(l["n"][:1], len(at), 0) if l["n"] is None else l["n"][np.clip(np.linspace(0, len(l["n"])-1, len(at)).round().astype(int), 0, None)], [l["g"]]*len(at)) if M.any() else np.zeros((len(at), 3)); m = len(P); sid = np.minimum(np.arange(m)*len(at)//max(m, 1), len(at)-1); [a.append(b) for a, b in zip(o, (P, N, T, M, c[sid], np.full(m, l["g"], object)))]
        return [np.concatenate(x) if x else np.zeros((0,)) for x in o]
    def ortho(s, view, w=1100, box=None, hide=None, det=True, only=None, kt=None):
        VIEW = dict(top=(0, 2, 1, 1, 1, 1), bottom=(0, 2, 1, -1, 1, -1), left=(2, 1, 0, 1, -1, -1), right=(2, 1, 0, -1, -1, 1), front=(0, 1, 2, -1, -1, -1), rear=(0, 1, 2, 1, -1, 1)); a, b, c, sa, sb, sc = VIEW[view]; ok = s.k != "era"
        if hide: ok &= np.array([re.match(hide, g) is None for g in s.g])
        if only: ok &= np.array([re.match(only, g) is not None for g in s.g])
        lo, hi = s.P[ok].reshape(-1, 3).min(0)-.05, s.P[ok].reshape(-1, 3).max(0)+.05
        if box: lo = np.array([lo[i] if box[2*i] is None else box[2*i] for i in range(3)]); hi = np.array([hi[i] if box[2*i+1] is None else box[2*i+1] for i in range(3)])
        k = (w-60)/(hi[a]-lo[a]); h = int((hi[b]-lo[b])*k)+60; I = np.full((h, w), -1, np.int64); B = np.zeros((h, w, 2)); zb = np.full((h, w), -1e9); pj = lambda P: (40+((P[..., a]-lo[a]) if sa > 0 else (hi[a]-P[..., a]))*k, 20+((P[..., b]-lo[b]) if sb > 0 else (hi[b]-P[..., b]))*k, P[..., c]*sc); sets = [(s.P[ok], s.N[ok], s.UV[ok], None)]
        if det and (s.items or s.lines):
            P, N, T, M, C, G = s.tri(); q = np.ones(len(P), bool)
            if hide: q &= np.array([re.match(hide, g) is None for g in G])
            if only: q &= np.array([re.match(only, g) is not None for g in G])
            sets.append((P[q], N[q], T[q], np.where(M[q][:, None], C[q]/.70, 1.0)))
        off = 0
        for P, *_ in sets:
            z = ((P.max(1) > lo) & (P.min(1) < hi)).all(1) & (np.cross(P[:, 1]-P[:, 0], P[:, 2]-P[:, 0])[:, c]*sc > 0); Q = np.where(z[:, None, None], P, 1e6); X, Y, Z = pj(Q); X = np.where(z[:, None], X, 0); Y = np.where(z[:, None], Y, 0); ras3(X, Y, Z, off, I, B, zb); off += len(P)
        img = np.full((h, w, 3), .83, np.float32); L = np.array([.35, .75, -.55]) if view != "rear" else np.array([.35, .75, .55]); L = L/np.linalg.norm(L); off = 0; ktex = _kt(kt)
        for j, (P, N, T, C) in enumerate(sets):
            m = (I >= off) & (I < off+len(P)); i = I[m]-off; b_ = B[m]; w3 = np.stack([b_[:, 0], b_[:, 1], 1-b_[:, 0]-b_[:, 1]], 1)[..., None]; uv = (T[i]*w3).sum(1); n = (N[i]*w3).sum(1); n /= np.linalg.norm(n, axis=1, keepdims=True)+1e-9
            if j == 0: t = s.tex; col = t[np.clip((uv[:, 1]*t.shape[0]).astype(int), 0, t.shape[0]-1), np.clip((uv[:, 0]*t.shape[1]).astype(int), 0, t.shape[1]-1)] if t is not None else np.full((len(uv), 3), .3); fl = s.flat[ok][i]; col = np.where(fl[:, None], e.srgb2lin(s.gc[ok][i]/255), col)
            else: col = ktex[np.clip((uv[:, 1]*TEX).astype(int), 0, TEX-1), np.clip((uv[:, 0]*TEX).astype(int), 0, TEX-1)]*C[i]
            img[m] = np.clip(col*(.55+1.25*np.clip(n@L, 0, 1)+.25*np.clip(n[:, 1:2], 0, 1))[:, None] if False else col*(.55+1.25*np.clip(n@L, 0, 1)+.25*np.clip(n[:, 1], 0, 1))[:, None]*1.5, 0, 1); off += len(P)
        img = (e.lin2srgb(img)*255).astype(np.uint8)[..., ::-1].copy(); span = hi[a]-lo[a]; st = .5 if span > 3.2 else .2 if span > 1.2 else .1
        for v in np.arange(np.ceil(lo[a]/st)*st, hi[a], st): x = int(40+((v-lo[a]) if sa > 0 else (hi[a]-v))*k); cv2.line(img, (x, 20), (x, h-40), (150, 90, 40) if abs(v) < 1e-6 else (200, 180, 160), 1); cv2.putText(img, f"{v:.1f}", (x-12, h-24), 0, .42, (0, 0, 160), 1, cv2.LINE_AA)
        for v in np.arange(np.ceil(lo[b]/st)*st, hi[b], st): y = int(20+((v-lo[b]) if sb > 0 else (hi[b]-v))*k); cv2.line(img, (40, y), (w-20, y), (150, 90, 40) if abs(v) < 1e-6 else (200, 180, 160), 1); cv2.putText(img, f"{v:.1f}", (4, y+4), 0, .42, (0, 0, 160), 1, cv2.LINE_AA)
        cv2.putText(img, f"{s.key} {view} -> {'xyz'[a]} ^ {'xyz'[b]}", (50, 15), 0, .5, (0, 0, 0), 1, cv2.LINE_AA); return img
def persp(c, w=640, h=400, yaw=40, pitch=18, dist=.8, fov=28, at=None):
    """透视小样（带细节）：太阳 + 天光，没有影子；快，用来找飘着、插错的零件"""
    ok = c.k != "era"; sets = [(c.P[ok], c.N[ok], c.UV[ok], None)]
    if c.items or c.lines: P, N, T, M, C, G = c.tri(); sets.append((P, N, T, np.where(M[:, None], C/.70, 1.0)))
    lo, hi = c.P[ok].reshape(-1, 3).min(0), c.P[ok].reshape(-1, 3).max(0); lo[2] = max(lo[2], -5.0); at = (lo+hi)/2*[1, .92, 1] if at is None else np.asarray(at, float); R = np.linalg.norm(hi-lo)/2; D = R/math.tan(math.radians(fov/2))*dist; y, p = math.radians(yaw), math.radians(pitch); f = -np.array([math.sin(y)*math.cos(p), math.sin(p), -math.cos(y)*math.cos(p)]); eye = at-f*D; r = np.cross(f, [0, 1, 0]); r /= np.linalg.norm(r); u = np.cross(r, f); W, H = 2*w, 2*h; k = W/2/math.tan(math.radians(fov/2)); I = np.full((H, W), -1, np.int64); B = np.zeros((H, W, 2)); zb = np.full((H, W), -1e9); off = 0; Zs = []
    for P, *_ in sets: q = P-eye; z = q@f; front = (z > .1).all(1) & ((np.cross(P[:, 1]-P[:, 0], P[:, 2]-P[:, 0])*(eye-P[:, 0])).sum(1) > 0); X = np.where(front[:, None], W/2+k*(q@r)/np.maximum(z, .1), 0); Y = np.where(front[:, None], H/2-k*(q@u)/np.maximum(z, .1), 0); ras3(X, Y, 1/np.maximum(z, .1), off, I, B, zb); off += len(P); Zs.append(1/np.maximum(z, .1))
    img = np.empty((H, W, 3), np.float32); img[:] = (.42, .33, .24); L = r*-.55+u*.62-f*.55; L /= np.linalg.norm(L); off = 0; kt = _kt()
    for j, (P, N, T, C) in enumerate(sets):
        m = (I >= off) & (I < off+len(P)); i = I[m]-off; b = np.stack([B[m][:, 0], B[m][:, 1], 1-B[m].sum(1)], 1)*1.0; iz = Zs[j][i]; b = b*0+np.stack([B[m][:, 0], B[m][:, 1], 1-B[m][:, 0]-B[m][:, 1]], 1); g = b/np.maximum(1/iz, 1e-6); g /= g.sum(1, keepdims=True); g = g[..., None]; uv = (T[i]*g).sum(1); n = (N[i]*g).sum(1); n /= np.linalg.norm(n, axis=1, keepdims=True)+1e-9
        if j == 0: t = c.tex; col = t[np.clip((uv[:, 1]*t.shape[0]).astype(int), 0, t.shape[0]-1), np.clip((uv[:, 0]*t.shape[1]).astype(int), 0, t.shape[1]-1)]; fl = c.flat[ok][i]; col = np.where(fl[:, None], e.srgb2lin(c.gc[ok][i]/255), col)
        else: col = kt[np.clip((uv[:, 1]*TEX).astype(int), 0, TEX-1), np.clip((uv[:, 0]*TEX).astype(int), 0, TEX-1)]*C[i]
        img[m] = col*(1.9*np.clip(n@L, 0, 1)+.55+.35*np.clip(n[:, 1], -1, 1))[:, None]*[1.06, 1, .9]; off += len(P)
    img = img/(1+img*.35); return (e.lin2srgb(np.clip(img, 0, 1)).reshape(h, 2, w, 2, 3).mean((1, 3))*255).astype(np.uint8)[..., ::-1].copy()
_ktx = {}
def _kt(d=None):
    d = d or os.environ.get("KITTEX", "/tmp/kittex")
    if d not in _ktx: c = cv2.imread(d+"/c.png"); _ktx[d] = e.srgb2lin(c[..., ::-1].astype(np.float32)/255)
    return _ktx[d]
def simp(p, n, tol):
    """折线抽稀（离原线不超过 tol）"""
    keep = np.zeros(len(p), bool); keep[[0, -1]] = True; st = [(0, len(p)-1)]
    while st:
        a, b = st.pop()
        if b-a < 2: continue
        d = p[b]-p[a]; l = np.linalg.norm(d); q = p[a+1:b]-p[a]; r = np.linalg.norm(np.cross(q, d/l), axis=1) if l > 1e-6 else np.linalg.norm(q, axis=1); i = int(np.argmax(r))
        if r[i] > tol: keep[a+1+i] = True; st += [(a, a+1+i), (a+1+i, b)]
    return p[keep], n[keep]
# 线 → 三角形。游戏里 KitArt.lua 用同一套做法（两边改要一起改）
PROF = dict(weld=[(-1.0, -.10), (-.55, .50), (.55, .50), (1.0, -.10)], seam=[(-1.0, .0), (1.0, .0)])
def strip(l):
    """焊缝、板缝：一条贴着表面的窄带；钢缆、管线：圆管。→ P N UV 漆面? 每一小截的中点"""
    k, p, n, r = l["k"], l["p"], l["n"], l["r"]; x, y, w, h = REG[k]; tube = k in ("cable", "rope", "strap", "steel", "dark", "rubber", "paint", "black"); oP, oN, oT, at = [], [], [], []; m = len(p)
    if m < 2: return np.zeros((0, 3, 3)), np.zeros((0, 3, 3)), np.zeros((0, 3, 2)), np.zeros(0, bool), np.zeros((1, 3))
    D = np.gradient(p, axis=0); D /= np.linalg.norm(D, axis=1, keepdims=True)+1e-12; nn = n if n is not None else np.tile([0., 1, 0], (m, 1)); X = np.cross(nn, D); X /= np.linalg.norm(X, axis=1, keepdims=True)+1e-12; Y = np.cross(D, X); prof = [(math.cos(t), math.sin(t)) for t in np.arange(7)*2*np.pi/6-np.pi/2] if tube else PROF[k]; q = np.array(prof)
    ring = [p[i]+X[i]*(q[:, :1]*r)+Y[i]*(q[:, 1:]*r) for i in range(m)]; qn = q.copy() if tube else np.array([(-.75, .66), (-.35, .94), (.35, .94), (.75, .66)] if k == "weld" else [(0, 1), (0, 1)], float); rn = [X[i]*qn[:, :1]+Y[i]*qn[:, 1:] for i in range(m)]; u = 2.0; c = len(q)-1; pr = 2*np.pi*r*1000 if tube else 0; vv = [2+(h-4 if k in ("cable", "rope", "strap") or not tube else min(h-4, pr))*j/c for j in range(c+1)]
    for i in range(m-1):
        L = np.linalg.norm(p[i+1]-p[i])*1000; cut = max(1, int(math.ceil(L/(w-6))))
        for s_ in range(cut):
            a, b = s_/cut, (s_+1)/cut; ln = L/cut
            if u+ln > w-2: u = 2.0 if ln > w*.5 else 2.0+((i*37+s_*11) % 7)*(w-6-ln)/8
            A, B = ring[i]*(1-a)+ring[i+1]*a, ring[i]*(1-b)+ring[i+1]*b; NA, NB = rn[i]*(1-a)+rn[i+1]*a, rn[i]*(1-b)+rn[i+1]*b
            for j in range(c):
                P4, N4, T4 = (A[j], B[j], B[j+1], A[j+1]), (NA[j], NB[j], NB[j+1], NA[j+1]), ((u, vv[j]), (u+ln, vv[j]), (u+ln, vv[j+1]), (u, vv[j+1]))
                for t in ((0, 1, 2), (0, 2, 3)): oP.append([P4[z] for z in t]); oN.append([N4[z] for z in t]); oT.append([T4[z] for z in t])
            at.append((p[i]*(1-(a+b)/2)+p[i+1]*(a+b)/2)); u += ln
    P, N, T = np.array(oP), np.array(oN), (np.array(oT)+(x, y))/TEX; g = np.cross(P[:, 1]-P[:, 0], P[:, 2]-P[:, 0]); f = (g*N.sum(1)).sum(1) < 0; P[f] = P[f][:, ::-1]; N[f] = N[f][:, ::-1]; T[f] = T[f][:, ::-1]; return P, N, T, np.full(len(P), k in PAINT), np.array(at)
# ================================================================ 打包（游戏里 ReplicatedStorage/KitMesh.lua 解）
LINES = ["weld", "seam", "cable", "rope", "strap", "steel", "dark", "rubber", "paint", "black"]
def _pal(C, w, k=5):
    """漆面零件染的颜色归成几种：游戏里一种颜色一块网格"""
    X = np.cbrt(np.maximum(C, 1e-4)).astype(np.float32); X = np.repeat(X, np.clip(np.round(w/np.median(w)), 1, 12).astype(int), 0); k = min(k, len(np.unique(np.round(X, 2), axis=0))); cv2.setRNGSeed(2); _, l, c = cv2.kmeans(X, k, None, (3, 60, 1e-4), 4, cv2.KMEANS_PP_CENTERS); return c**3
def pack(c, k=5):
    """→ (DT1 字节, { g 组名, t 漆色（sRGB 0..1，乘在零件库的浅灰漆上） })"""
    import struct; names = list(vk.K); it = c.items; ln = [l for l in c.lines if len(l["p"]) >= 2]; near = lambda C, pal: ((np.cbrt(np.maximum(C, 1e-4))[:, None]-np.cbrt(pal)[None])**2).sum(-1).argmin(1); pc = np.zeros((0, 3))
    if it: pc = c.color(np.array([i["p"] for i in it]), np.array([i["R"][:, 1] for i in it]), [i["g"] for i in it], [c.big(i) for i in it]); pc = np.array([i["t"] if i["t"] is not None else q for i, q in zip(it, pc)], float); w = np.array([vk.get(i["k"])[3].sum() for i in it], float)
    pal = _pal(pc[w > 0], w[w > 0], k) if it and (w > 0).any() else np.full((1, 3), .3); out = []
    for l in ln:      # 漆面的线（焊缝）跨过迷彩的边：照底下的颜色断开
        L = dict(l)
        if l["k"] in PAINT:
            C = c.color(l["p"], l["n"], [l["g"]]*len(l["p"])) if l["t"] is None else np.tile(l["t"], (len(l["p"]), 1)); t = near(C, pal); s_ = 0
            for i in range(1, len(t)+1):
                if i == len(t) or t[i] != t[s_]: a, b = s_, min(i+1, len(t)); (b-a >= 2) and out.append(dict(l, p=l["p"][a:b], n=l["n"][a:b], ti=int(t[s_])+1)); s_ = i
        else: L["ti"] = 0; out.append(L)
    ln = [dict(l, p=l["p"][i:i+240], n=(l["n"] if l["n"] is not None else np.tile([0., 1, 0], (len(l["p"]), 1)))[i:i+240]) for l in out for i in range(0, max(len(l["p"])-1, 1), 239)]; gs = sorted({i["g"] for i in it} | {l["g"] for l in ln}, key=lambda g: (g != "Body", g)); by = lambda a: np.asarray(a, np.uint8).tobytes(); sh = lambda a: (lambda u: (u & 255).astype(np.uint8).tobytes()+(u >> 8).astype(np.uint8).tobytes())(np.asarray(np.round(a), np.int64).astype(np.int16).view(np.uint16))
    import vehart as va; Q = np.array([va.quat(i["R"]) for i in it]).reshape(-1, 4); P = np.array([i["p"] for i in it]).reshape(-1, 3)*2800; o = np.lexsort((P[:, 2], [names.index(i["k"]) for i in it], [gs.index(i["g"]) for i in it])) if it else np.zeros(0, int); it = [it[i] for i in o]; Q, P, pc = Q[o], P[o], pc[o]; assert np.abs(P).max(initial=0) < 32767
    b = b"DT1\x01"+struct.pack("<HHH", len(it), len(ln), sum(len(l["p"]) for l in ln))+by([names.index(i["k"]) for i in it])+by([gs.index(i["g"]) for i in it])+by(near(pc, pal)+1 if len(it) else [])+by([int(round(i["s"]*100)) for i in it])+b"".join(sh(Q[:, j]*32767) for j in range(3))+b"".join(sh(P[:, j]) for j in range(3))
    D = [np.diff(np.round(l["p"]*2800), axis=0, prepend=0) for l in ln]; D = np.concatenate(D) if D else np.zeros((0, 3)); n = np.concatenate([l["n"] for l in ln]) if ln else np.zeros((0, 3)); n = n/(np.abs(n).sum(1, keepdims=True)+1e-12); u, v = n[:, 0], n[:, 2]; f = n[:, 1] < 0; u, v = np.where(f, (1-np.abs(v))*np.where(u >= 0, 1, -1), u), np.where(f, (1-np.abs(u))*np.where(v >= 0, 1, -1), v)
    b += by([LINES.index(l["k"]) for l in ln])+by([gs.index(l["g"]) for l in ln])+by([l["ti"] for l in ln])+by([int(round(l["r"]*10000)) for l in ln])+by([len(l["p"]) for l in ln])+b"".join(sh(D[:, j]) for j in range(3))+by(np.round(u*127)+128)+by(np.round(v*127)+128); T = np.clip(e.lin2srgb(np.clip(pal/.70, 0, 1)), 0, 1); return b, dict(g=gs, t=[[round(float(x), 3) for x in t] for t in T])
def kitpack(qc=80, qn=64):
    """零件库 → models/art/kit_veh.art（所有地面载具共用）"""
    import struct, tempfile, imgcodec as ic, meshpack as mp, kittex, vehart as va; A = kittex.build(); STEP, UVQ = .0007, 1/4096; F = [[], [], []]; K = []; n0 = 0
    for k in vk.K:
        P, N, T, M = vk.get(k); P = P*2.8; r = []
        for q in (M, ~M):
            if q.any(): g3 = np.round(P[q]/STEP).astype(np.int64); X = np.unique(g3.reshape(-1, 3), axis=0, return_inverse=True)[1]; o = mp.arrange(g3, va.cc(X.reshape(-1, 3))[0]); [f.append(x[q][o]) for f, x in zip(F, (P, N, T))]
            r += [n0, int(q.sum())]; n0 += int(q.sum())
        K.append(r)
    mesh = mp.enc(*[np.concatenate(f) for f in F], STEP, UVQ); c = kittex.srgb(A.c)*255; n = np.stack([A.n[..., 0]*127.5+127.5, A.n[..., 1]*127.5+127.5], -1); r = cv2.resize(A.r*255, (512, 512), interpolation=cv2.INTER_AREA); m = cv2.resize(A.m*255, (256, 256), interpolation=cv2.INTER_AREA); blob = []; off = 0
    def put(b): nonlocal off; blob.append(b); off += len(b); return [off-len(b), len(b)]
    J = dict(v=1, kind="kit", key="veh", parts=[], mesh=put(ic.pack(mesh)), kit=K, names=list(vk.K), reg={k: list(v) for k, v in REG.items()}, tex=TEX, lines=[dict(name=k, **(dict(paint=True) if k in PAINT else {}), **(dict(wrap=True) if k in ("cable", "rope", "strap") else {})) for k in LINES]); J["img"] = [dict(c=put(ic.pack(ic.rgb(c, qc, qc-10))), n=put(ic.pack(ic.raw([n[..., 0], n[..., 1]], [ic.table(qn)]*2))), r=put(ic.pack(ic.raw([r], [ic.table(60)]))), m=put(ic.pack(ic.raw([m], [ic.table(60)]))))]
    j = json.dumps(J, separators=(",", ":")).encode(); b = b"VA1"+struct.pack("<I", len(j))+j+b"".join(blob); open(f"{ROOT}/models/art/kit_veh.art", "wb").write(b); print(f"零件库：{len(K)} 种 {n0} 面，{len(b)//1024}K（网格 {J['mesh'][1]//1024}K 色 {J['img'][0]['c'][1]//1024}K 法线 {J['img'][0]['n'][1]//1024}K）")
def buried(c):
    """埋在车体里头、转到哪都看不见的零件 → 每个零件露出来多少（只跟自己这一组比：炮塔会转开）"""
    f = np.ones(len(c.items)); rng = np.random.default_rng(5); m, k = 24, 14
    for g in {i["g"] for i in c.items}:
        ix = [j for j, i in enumerate(c.items) if i["g"] == g]; R, _ = c.rays(g); Q = []; D = []
        for j in ix: i = c.items[j]; P, N, *_ = vk.get(i["k"]); q = rng.integers(0, len(P), m); Q.append(np.repeat((P[q].mean(1)*i["s"])@i["R"].T+i["p"]+N[q, 0]@i["R"].T*.004, k, 0)); D.append(e.cosdirs(N[q, 0]@i["R"].T, k, rng).reshape(-1, 3))
        t, _ = R.hit(np.concatenate(Q), np.concatenate(D), 6.0); f[ix] = (~np.isfinite(t)).reshape(len(ix), -1).mean(1)
    return f
def load(key, tex=True, log=print):
    import vehdet_cars as vc; c = Car(key, log, tex); vc.dress(c); f = buried(c); c.lost = [f"{i['k']} {np.round(i['p'], 2)} {i['g']}" for i, x in zip(c.items, f) if x < .025]; c.items = [i for i, x in zip(c.items, f) if x >= .025]
    if c.lost: log(f"  埋在里头去掉 {len(c.lost)} 个")
    return c
if __name__ == "__main__":
    cmd = sys.argv[1]; o = dict(a.split("=", 1) for a in sys.argv[2:] if "=" in a); pos = [a for a in sys.argv[2:] if "=" not in a]
    if cmd == "kit": kitpack()
    if cmd == "size":
        import imgcodec as ic
        for k in pos: c = load(k, True, lambda *a: None); b, J = pack(c); print(k, len(c.items), len(c.lines), "→", len(ic.pack(b)), "字节", J["g"], J["t"])
    if cmd == "view":
        c = load(pos[0]) if o.get("det", "1") != "0" else Car(pos[0]); box = [float(x) if x else None for x in o["box"].split(",")] if "box" in o else None; I = [c.ortho(v, int(o.get("w", 1100)), box, o.get("hide"), o.get("det", "1") != "0", o.get("only")) for v in o.get("views", "top").split(",")]; w = max(i.shape[1] for i in I); cv2.imwrite(pos[1], np.vstack([cv2.copyMakeBorder(i, 0, 0, 0, w-i.shape[1], cv2.BORDER_CONSTANT, value=(255, 255, 255)) for i in I]), [1, 88]); [print("  !", x) for x in c.warn]
        if o.get("stat"):
            import collections; q = collections.Counter(); [q.update({i["k"]: len(vk.get(i["k"])[0])}) for i in c.items]; [q.update({"线 "+l["k"]: len(strip(l)[0])}) for l in c.lines]; print("  面数", q.most_common(16))
        if c.items or c.lines: P = c.tri(); print(f"{pos[0]}：零件 {len(c.items)} 个、线 {len(c.lines)} 条，共 {len(P[0])} 面")
