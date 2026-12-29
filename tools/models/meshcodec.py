"""把网格压成脚本里放得下的一串字（ReplicatedStorage/MeshCodec.lua 在游戏里解）。
  enc(顶点 N×3, 面 M×3, 法线 N×3 或 None, UV N×2 或 None) → 字节（没压过；imgcodec.pack 压 Zstd、b64 转字）；dec(字节) → 同样四样（对答案用）
  格式 MC1：'MC1' 标志（1 有法线、2 有 UV）；nv nf（u32）；包围盒最小角、边长（f32×6）；[UV 最小、跨度 f32×4]；
    然后一层层排（同类的数挨着，Zstd 才压得动）：x y z 各 16 位、和前一个顶点的差、低字节层 + 高字节层；法线八面体展开 2×8 位的差；UV 2×16 位同位置；
    索引存「目前用到的最大编号 − 这个编号」，低字节层 + 高字节层。面和顶点按显卡缓存的顺序重排过"""
import numpy as np, struct
def order(F, nv):
    """面按缓存友好的顺序排（没装 meshoptimizer 就按原样），顶点按头一次用到的顺序重编号"""
    try:
        import meshoptimizer as mo; o = np.zeros(F.size, np.uint32); mo.optimize_vertex_cache(o, F.astype(np.uint32).reshape(-1), index_count=F.size, vertex_count=nv); F = o.reshape(-1, 3).astype(np.int64)
    except Exception: pass
    # 每个面转到编号最小的角打头（绕向不变），索引更好压
    k = np.argmin(F, 1); F = np.stack([F[np.arange(len(F)), (k+i) % 3] for i in range(3)], 1); _, first = np.unique(F.reshape(-1), return_index=True); seq = F.reshape(-1)[np.sort(first)]; re = np.full(nv, -1); re[seq] = np.arange(len(seq)); return re[F], seq
def _lohi(a): a = np.asarray(a) & 0xFFFF; return (a & 255).astype(np.uint8).tobytes()+(a >> 8).astype(np.uint8).tobytes()
def octa(n):
    n = n/np.maximum(np.abs(n).sum(1, keepdims=True), 1e-12); p = n[:, [0, 2]]; s = np.where(p >= 0, 1, -1); return np.where(n[:, 1:2] >= 0, p, (1-np.abs(p[:, ::-1]))*s)
def unocta(p):
    y = 1-np.abs(p).sum(1); s = np.where(p >= 0, 1, -1); q = np.where(y[:, None] >= 0, p, (1-np.abs(p[:, ::-1]))*s); n = np.stack([q[:, 0], y, q[:, 1]], 1); return n/np.linalg.norm(n, axis=1, keepdims=True)
def enc(V, F, N=None, T=None, box=None):
    V = np.asarray(V, float); F, seq = order(np.asarray(F, np.int64), len(V)); V = V[seq]; assert len(V) < 65536
    lo, hi = box if box is not None else (V.min(0), V.max(0)); lo = np.asarray(lo, float); ex = np.maximum(np.asarray(hi, float)-lo, 1e-6); out = [b"MC1", struct.pack("<BII6f", (N is not None)+2*(T is not None), len(V), len(F), *lo, *ex)]; Q = np.round((V-lo)/ex*65535).astype(np.int64).clip(0, 65535); d = lambda a: np.diff(a, prepend=0)
    if T is not None: T = np.asarray(T, float)[seq]; tl = T.min(0); te = np.maximum(T.max(0)-tl, 1e-6); out.append(struct.pack("<4f", *tl, *te))
    for k in range(3): out.append(_lohi(d(Q[:, k])))
    if N is not None: o = np.round(octa(np.asarray(N, float)[seq])*127).astype(np.int64); out += [(d(o[:, k]) & 255).astype(np.uint8).tobytes() for k in (0, 1)]
    if T is not None: q = np.round((T-tl)/te*65535).astype(np.int64); out += [_lohi(d(q[:, k])) for k in (0, 1)]
    f = F.reshape(-1); hw = np.maximum.accumulate(np.r_[-1, f])[:-1]+1; return b"".join(out)+_lohi(hw-f)
def dec(b):
    assert b[:3] == b"MC1"; fl, nv, nf, *bx = struct.unpack_from("<BII6f", b, 3); p = 3+33; lo, ex = np.array(bx[:3]), np.array(bx[3:]); T = N = None
    if fl & 2: t = struct.unpack_from("<4f", b, p); p += 16
    def u16(n):
        nonlocal p; a = np.frombuffer(b, np.uint8, n, p).astype(np.int64)+np.frombuffer(b, np.uint8, n, p+n).astype(np.int64)*256; p += 2*n; return a
    V = np.stack([np.cumsum(u16(nv)) & 0xFFFF for _ in range(3)], 1)/65535*ex+lo
    if fl & 1: o = []; [o.append(((np.cumsum(np.frombuffer(b, np.uint8, nv, p+k*nv).astype(np.int64))+128) & 255)-128) for k in (0, 1)]; p += 2*nv; N = unocta(np.stack(o, 1)/127)
    if fl & 2: T = np.stack([np.cumsum(u16(nv)) & 0xFFFF for _ in range(2)], 1)/65535*np.array(t[2:])+np.array(t[:2])
    c = u16(nf*3); F = np.zeros(nf*3, np.int64); hw = 0
    for i, x in enumerate(c.tolist()): F[i] = hw-x; hw = max(hw, F[i]+1)
    return V, F.reshape(-1, 3), N, T
