"""整辆车的网格压成一段字节（ReplicatedStorage/MeshCodec.lua 的 MC.open2 在游戏里解）。比 meshcodec.py（MC1）再小一半：位置不重复存、贴图坐标和法线靠前面的面推出来。
  enc(U 位置 N×3, W 角→位置, F 面（角号）M×3, 法线 每角, UV 每角, step 位置一格多大, uvq UV 一格多大) → 字节；dec(字节) → (U, W, F, N, T)（对答案用）
  格式 MC2（一串数按低字节层、高字节层分开放，Zstd 才压得动；前三个数 nu nw nf）：
    （标志：1 = 贴图坐标不镜像，2 / 4 = idx / ref 太大、多一层字节）
    idx  每个面三个角：hw − 角号（hw = 用到过的最大角号 + 1；等于 0 就是新角）
    ref  每个新角：0 = 新位置，k = 用过的位置里倒数第 k 个
    px py pz  每个新位置和推测值的差：三角形另外两个角 a b、隔着 ab 那条边的旧三角形的第三个角 c → a + b − c；没有就用 a；整段头一个用 0
    n1 n2  法线八面体展开（±511），和「这个面自己的法线」的差
    t1 t2  贴图坐标：有 c 就按 abc 的平面往外推，没有 c 按「和模型上一样的形状」摆，只有一个 a 就用 a；都没有用上一个角"""
import numpy as np, struct, numba as nb
Q = 511.0
def zig(a): a = np.asarray(a, np.int64); return np.where(a >= 0, a * 2, -a * 2 - 1)
def lohi(a, wide=False): a = np.asarray(a, np.int64); assert a.min(initial=0) >= 0 and a.max(initial=0) < (1 << 24 if wide else 65536), (a.min(), a.max()); return b"".join((a >> 8 * i & 255).astype(np.uint8).tobytes() for i in range(3 if wide else 2))
@nb.njit(cache=True)
def _oct(x, y, z):
    s = abs(x) + abs(y) + abs(z)
    if s < 1e-12: return 0.0, 0.0
    a = x / s; b = z / s
    if y < 0:
        c = (1 - abs(b)) * (1 if a >= 0 else -1); b = (1 - abs(a)) * (1 if b >= 0 else -1); a = c
    return a, b
@nb.njit(cache=True)
def _unoct(a, b):
    y = 1 - abs(a) - abs(b); x = a; z = b
    if y < 0: x = (1 - abs(b)) * (1 if a >= 0 else -1); z = (1 - abs(a)) * (1 if b >= 0 else -1)
    k = 1 / (x * x + y * y + z * z) ** 0.5; return x * k, y * k, z * k
@nb.njit(cache=True)
def _rnd(x): return int(np.floor(x + 0.5))
@nb.njit(cache=True)
def _run(F, W, U, N, T, q, uq, sgn, encd, R):
    """编码、解码走同一段：encd 真 = 从 U N T 算差写进 R；假 = 从 R 读差填 U N T。F W 都是解好的。U、T 是格子数（整数），N 是八面体整数"""
    nf = len(F); EW = {}; EP = {}; EW[-1] = 0; EP[-1] = 0; hw = 0; hp = 0; ip = 0; it = 0; M = 1 << 20
    for f in range(nf):
        c0, c1, c2 = F[f, 0], F[f, 1], F[f, 2]
        for k in range(3):
            d = F[f, k]
            if d < hw: continue
            a = F[f, (k + 1) % 3]; b = F[f, (k + 2) % 3]; ka = a < hw; kb = b < hw; p = W[d]
            pa = W[a] if ka else -1; pb = W[b] if kb else -1
            if p >= hp:      # 新位置
                g0 = g1 = g2 = 0.0; c = -1
                if ka and kb:
                    ky = min(pa, pb) * M + max(pa, pb)
                    if ky in EP: c = EP[ky]
                if c >= 0: g0 = U[pa, 0] + U[pb, 0] - U[c, 0]; g1 = U[pa, 1] + U[pb, 1] - U[c, 1]; g2 = U[pa, 2] + U[pb, 2] - U[c, 2]
                elif ka: g0, g1, g2 = U[pa, 0], U[pa, 1], U[pa, 2]
                elif kb: g0, g1, g2 = U[pb, 0], U[pb, 1], U[pb, 2]
                elif hp > 0: g0, g1, g2 = U[hp - 1, 0], U[hp - 1, 1], U[hp - 1, 2]
                if encd: R[ip, 0] = U[p, 0] - g0; R[ip, 1] = U[p, 1] - g1; R[ip, 2] = U[p, 2] - g2
                else: U[p, 0] = g0 + R[ip, 0]; U[p, 1] = g1 + R[ip, 1]; U[p, 2] = g2 + R[ip, 2]
                ip += 1; hp += 1
            hw += 1
            # 贴图坐标
            h0 = h1 = 0.0; c = -1
            if ka and kb:
                ky = min(a, b) * M + max(a, b)
                if ky in EW: c = EW[ky]
            done = False
            if c >= 0:
                q0 = W[c]; e0 = U[pa, 0] - U[q0, 0]; e1 = U[pa, 1] - U[q0, 1]; e2 = U[pa, 2] - U[q0, 2]; f0 = U[pb, 0] - U[q0, 0]; f1 = U[pb, 1] - U[q0, 1]; f2 = U[pb, 2] - U[q0, 2]; g0 = U[p, 0] - U[q0, 0]; g1 = U[p, 1] - U[q0, 1]; g2 = U[p, 2] - U[q0, 2]
                ee = e0 * e0 + e1 * e1 + e2 * e2; ff = f0 * f0 + f1 * f1 + f2 * f2; ef = e0 * f0 + e1 * f1 + e2 * f2; ge = g0 * e0 + g1 * e1 + g2 * e2; gf = g0 * f0 + g1 * f1 + g2 * f2; dt = ee * ff - ef * ef
                if dt > ee * ff * 1e-4 and dt > 0:
                    al = (ge * ff - gf * ef) / dt; be = (gf * ee - ge * ef) / dt
                    if abs(al) < 64 and abs(be) < 64: h0 = T[c, 0] + al * (T[a, 0] - T[c, 0]) + be * (T[b, 0] - T[c, 0]); h1 = T[c, 1] + al * (T[a, 1] - T[c, 1]) + be * (T[b, 1] - T[c, 1]); done = True
            if not done and ka and kb:
                e0 = U[pb, 0] - U[pa, 0]; e1 = U[pb, 1] - U[pa, 1]; e2 = U[pb, 2] - U[pa, 2]; g0 = U[p, 0] - U[pa, 0]; g1 = U[p, 1] - U[pa, 1]; g2 = U[p, 2] - U[pa, 2]; ee = e0 * e0 + e1 * e1 + e2 * e2
                if ee > 0:
                    al = (g0 * e0 + g1 * e1 + g2 * e2) / ee; x0 = e1 * g2 - e2 * g1; x1 = e2 * g0 - e0 * g2; x2 = e0 * g1 - e1 * g0; be = (x0 * x0 + x1 * x1 + x2 * x2) ** 0.5 / ee * sgn; u0 = T[b, 0] - T[a, 0]; u1 = T[b, 1] - T[a, 1]
                    if abs(al) < 64 and abs(be) < 64: h0 = T[a, 0] + al * u0 - be * u1; h1 = T[a, 1] + al * u1 + be * u0; done = True
            if not done:
                if ka: h0, h1 = T[a, 0], T[a, 1]
                elif kb: h0, h1 = T[b, 0], T[b, 1]
                elif d > 0: h0, h1 = T[d - 1, 0], T[d - 1, 1]
            h0 = _rnd(h0); h1 = _rnd(h1)
            if encd: R[d, 5] = T[d, 0] - h0; R[d, 6] = T[d, 1] - h1
            else: T[d, 0] = h0 + R[d, 5]; T[d, 1] = h1 + R[d, 6]
        # 这个面的三个位置都有了：新角的法线
        p0, p1, p2 = W[c0], W[c1], W[c2]; e0 = U[p1, 0] - U[p0, 0]; e1 = U[p1, 1] - U[p0, 1]; e2 = U[p1, 2] - U[p0, 2]; g0 = U[p2, 0] - U[p0, 0]; g1 = U[p2, 1] - U[p0, 1]; g2 = U[p2, 2] - U[p0, 2]
        o0, o1 = _oct(e1 * g2 - e2 * g1, e2 * g0 - e0 * g2, e0 * g1 - e1 * g0); o0 = _rnd(o0 * 511.0); o1 = _rnd(o1 * 511.0)
        for k in range(3):
            d = F[f, k]
            if d >= it:
                if encd: R[d, 3] = N[d, 0] - o0; R[d, 4] = N[d, 1] - o1
                else: N[d, 0] = o0 + R[d, 3]; N[d, 1] = o1 + R[d, 4]
        it = hw
        for k in range(3):
            a = F[f, k]; b = F[f, (k + 1) % 3]; c = F[f, (k + 2) % 3]; EW[min(a, b) * M + max(a, b)] = c; EP[min(W[a], W[b]) * M + max(W[a], W[b])] = W[c]
@nb.njit(cache=True)
def _order(F, W, L, nb0, nb1, start):
    """面的顺序：一片一片来（L 片号），一片里从起点沿公共边往外长（先进后出，刚解出来的边接着用）；片的顺序也沿着相邻的走"""
    n = len(F); out = np.empty(n, np.int64); seen = np.zeros(n, np.bool_); st = np.empty(n * 3 + 3, np.int64); pend = np.empty(n * 3 + 3, np.int64); o = 0; h = 0; pn = 0
    for s in start:
        if seen[s]: continue
        pend[0] = s; pn = 1; ph = 0
        while ph < pn:
            r = pend[ph]; ph += 1
            if seen[r]: continue
            st[0] = r; h = 1; seen[r] = True
            while h > 0:
                h -= 1; f = st[h]; out[o] = f; o += 1
                for k in range(nb0[f], nb0[f + 1]):
                    g = nb1[k]
                    if seen[g]: continue
                    if L[g] == L[f]: seen[g] = True; st[h] = g; h += 1
                    elif pn < len(pend): pend[pn] = g; pn += 1
    return out
def arrange(P, L):
    """P 面×3×3（格子数）、L 片号 → 面的顺序"""
    q = P.reshape(-1, 3); _, i = np.unique(q, axis=0, return_inverse=True); F = i.reshape(-1, 3); N = F.max() + 1; e = np.stack([F, F[:, [1, 2, 0]]], -1).reshape(-1, 2); e.sort(1); k = e[:, 0].astype(np.int64) * N + e[:, 1]; t = np.repeat(np.arange(len(F)), 3); o = np.argsort(k, kind="stable"); k, t = k[o], t[o]; same = np.where(k[1:] == k[:-1])[0]; a, b = t[same], t[same + 1]; a, b = np.concatenate([a, b]), np.concatenate([b, a]); o = np.lexsort((L[a] != L[b], a)) if len(a) else np.zeros(0, int); a, b = a[o], b[o]; s = np.searchsorted(a, np.arange(len(F) + 1)); return _order(F, F, np.asarray(L, np.int64), s, b, np.arange(len(F)))
def enc(P, N, T, step, uvq, L=None, sgn=1.0):
    """P 面×3×3（studs）、N 面×3×3、T 面×3×2（0..1）→ (字节, 面的新顺序)。同一段里的面接着推，多段拼一起就先排好顺序再喂进来"""
    P = np.asarray(P, float); lo = P.min((0, 1)); G = np.round((P - lo) / step).astype(np.int64); assert G.max() < 65536; TT = np.round(np.asarray(T, float) / uvq).astype(np.int64); n = np.asarray(N, float); s = np.abs(n).sum(-1, keepdims=True); m = n / np.maximum(s, 1e-12); a, b = m[..., 0], m[..., 2]; f = m[..., 1] < 0; a, b = np.where(f, (1 - np.abs(b)) * np.where(a >= 0, 1, -1), a), np.where(f, (1 - np.abs(a)) * np.where(b >= 0, 1, -1), b); O = np.stack([np.floor(a * Q + 0.5), np.floor(b * Q + 0.5)], -1).astype(np.int64)
    key = np.concatenate([G.reshape(-1, 3), O.reshape(-1, 2), TT.reshape(-1, 2)], 1); _, fi, iv = np.unique(key, axis=0, return_index=True, return_inverse=True); iv = iv.reshape(-1); r = np.argsort(np.argsort(fi)); W_ = r[iv].reshape(-1, 3); fi = np.sort(fi); nw = len(fi)      # 角号 = 头一次出现的顺序
    gp = G.reshape(-1, 3)[fi]; _, pi, pv = np.unique(gp, axis=0, return_index=True, return_inverse=True); pv = pv.reshape(-1); r = np.argsort(np.argsort(pi)); W = r[pv]; U = gp[np.sort(pi)].astype(np.float64); nu = len(U)
    F = W_.astype(np.int64); Nn = O.reshape(-1, 2)[fi].astype(np.float64); Tn = TT.reshape(-1, 2)[fi].astype(np.float64); R = np.zeros((max(nw, nu), 7)); _run(F, W, U, Nn, Tn, step, uvq, sgn, True, R)
    fl = F.reshape(-1); hw = np.maximum.accumulate(np.r_[-1, fl])[:-1] + 1; idx = hw - fl; hp = np.maximum.accumulate(np.r_[-1, W])[:-1] + 1; ref = hp - W; z = lambda k, m: lohi(zig(np.round(R[:m, k])))
    wi, wr = bool(idx.max(initial=0) > 65535), bool(ref.max(initial=0) > 65535); return b"MC2" + struct.pack("<BIII3fff", (1 if sgn > 0 else 0) + 2 * wi + 4 * wr, nu, nw, len(F), *lo, step, uvq) + lohi(idx, wi) + lohi(ref, wr) + b"".join(z(k, nu) for k in (0, 1, 2)) + b"".join(z(k, nw) for k in (3, 4, 5, 6))
def dec(b):
    assert b[:3] == b"MC2"; s, nu, nw, nf, x, y, zz, step, uvq = struct.unpack_from("<BIII3fff", b, 3); p = 3 + 33
    def rd(n, w=2): nonlocal p; a = sum(np.frombuffer(b, np.uint8, n, p + n * i).astype(np.int64) << 8 * i for i in range(w)); p += w * n; return a
    un = lambda a: np.where(a % 2 == 0, a // 2, -(a + 1) // 2); idx, ref = rd(nf * 3, 3 if s & 2 else 2), rd(nw, 3 if s & 4 else 2); F = np.zeros(nf * 3, np.int64); hw = 0
    for i, v in enumerate(idx.tolist()): F[i] = hw - v; hw = max(hw, F[i] + 1)
    W = np.zeros(nw, np.int64); hp = 0
    for i, v in enumerate(ref.tolist()): W[i] = hp - v; hp = max(hp, W[i] + 1)
    R = np.zeros((max(nw, nu), 7)); 
    for k in (0, 1, 2): R[:nu, k] = un(rd(nu))
    for k in (3, 4, 5, 6): R[:nw, k] = un(rd(nw))
    U = np.zeros((nu, 3)); N = np.zeros((nw, 2)); T = np.zeros((nw, 2)); F = F.reshape(-1, 3); _run(F, W, U, N, T, step, uvq, 1.0 if s & 1 else -1.0, False, R); a, b_ = N[:, 0] / Q, N[:, 1] / Q; Y = 1 - np.abs(a) - np.abs(b_); X = np.where(Y < 0, (1 - np.abs(b_)) * np.where(a >= 0, 1, -1), a); Z = np.where(Y < 0, (1 - np.abs(a)) * np.where(b_ >= 0, 1, -1), b_); n = np.stack([X, Y, Z], 1); n /= np.linalg.norm(n, axis=1, keepdims=True); return U * step + np.array([x, y, zz]), W, F, n, T * uvq
