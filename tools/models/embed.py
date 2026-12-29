"""把原模型（models/veh、models/air 的 GLB）离线做成能直接装在地点文件里的实体模型：打开就有，不用在 Studio 里导入。

Roblox 的 UnionOperation 把网格原样存在文件里（属性 MeshData2，格式 CSGMDL5）——MeshPart 只能指向上传过的资源，它不用。
它没有贴图，只有顶点色：所以迷彩、落土、明暗都算进顶点色；迷彩的边界沿着原贴图的边切开三角形，近看也是清楚的一条线。

  python tools/models/embed.py veh/ztz99a2 air/j20_v6 …      烘焙，写 models/embed/<veh|air>_<键>.bin
  python tools/models/embed.py --list                        列出游戏用得到的模型键
  python tools/models/embed.py --meta                        汇总写 src/ReplicatedStorage/EmbedMeta.lua

每一步：
  1 读 GLB，按「会一起动的一组」归并（车体、炮塔、炮、每个车轮、爆反组、舵面……），车内、切出来的单块爆反不要
  2 从外面看不见的三角形去掉（往四面八方打射线；炮塔转几个角度都看不见才算），翻面的转正，两面都看得见的薄板两面都留
  3 减面（meshoptimizer，整辆车用同一个误差）
  4 原表面撒点取颜色 → 聚成几种漆色 → 在漆色交界处细分、沿交界线切开
  5 每个顶点：漆色 × 环境光遮蔽 × 落土（朝上的面、下半截、轮子、犄角里），按误差继续细分
  6 写 CSGMDL5
依赖：numpy scipy opencv-python meshoptimizer embreex"""
import json, os, struct, sys, time, zlib, re
import numpy as np
ROOT = os.path.abspath(os.path.dirname(__file__) + "/../..")
OUT = ROOT + "/models/embed"

# ---------------------------------------------------------------- Lua 表 → Python
def lua_table(s, i=0):
    """只认数据表：{ a = 1, [2] = "x", { … }, true }；返回 (值, 位置)"""
    ws = re.compile(r"(?:\s+|--[^\n]*)*"); num = re.compile(r"-?(?:0x[0-9a-fA-F]+|\d*\.?\d+(?:[eE][-+]?\d+)?)"); name = re.compile(r"[A-Za-z_]\w*"); st = re.compile(r'"((?:[^"\\]|\\.)*)"')
    def val(i):
        i = ws.match(s, i).end(); c = s[i]
        if c == "{":
            d = {}; n = 0; i += 1
            while True:
                i = ws.match(s, i).end()
                if s[i] == "}": return d, i + 1
                if s[i] in ",;": i += 1; continue
                if s[i] == "[":
                    k, i = val(i + 1); i = ws.match(s, i).end(); assert s[i] == "]"; i = ws.match(s, i + 1).end(); assert s[i] == "="; v, i = val(i + 1); d[k] = v; continue
                m = name.match(s, i)
                if m:
                    j = ws.match(s, m.end()).end()
                    if s[j] == "=": v, i = val(j + 1); d[m.group()] = v; continue
                v, i = val(i); n += 1; d[n] = v
        if c == '"': m = st.match(s, i); return m.group(1), m.end()
        m = num.match(s, i)
        if m: return float(m.group()), m.end()
        m = name.match(s, i); w = m.group(); return {"true": True, "false": False, "nil": None}.get(w, w), m.end()
    return val(i)
_meta = {}
def meta(kind):
    if kind not in _meta:
        s = open(ROOT + "/src/ReplicatedStorage/" + ("ImportedMeta.lua" if kind == "veh" else "ImportedAir.lua"), encoding="utf-8").read()
        _meta[kind] = lua_table(s, s.index("\nreturn ") + 8)[0]
    return _meta[kind]
def vec(t): return np.array([t[1], t[2], t[3]], float)

# ---------------------------------------------------------------- GLB
def srgb2lin(c): c = np.asarray(c, np.float32); return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
def lin2srgb(c): c = np.clip(np.asarray(c, np.float32), 0, 1); return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)
class Tex:
    """贴图：线性颜色 + 逐级缩小"""
    def __init__(self, a):
        import cv2
        self.m = [a]
        while min(a.shape[:2]) > 1 and len(self.m) < 12:
            a = cv2.resize(a, (max(1, a.shape[1] // 2), max(1, a.shape[0] // 2)), interpolation=cv2.INTER_AREA)
            if a.ndim == 2: a = a[..., None]
            self.m.append(a)
    def get(self, uv, lod):
        out = np.zeros((len(uv), self.m[0].shape[2]), np.float32); lv = np.clip(np.round(lod).astype(int), 0, len(self.m) - 1)
        for l in np.unique(lv):
            k = lv == l; a = self.m[l]; h, w = a.shape[:2]; x = (uv[k, 0] % 1) * w - 0.5; y = (uv[k, 1] % 1) * h - 0.5; x0 = np.floor(x).astype(int); y0 = np.floor(y).astype(int); fx = (x - x0)[:, None]; fy = (y - y0)[:, None]
            g = lambda i, j: a[np.mod(j, h), np.mod(i, w)]
            out[k] = (g(x0, y0) * (1 - fx) + g(x0 + 1, y0) * fx) * (1 - fy) + (g(x0, y0 + 1) * (1 - fx) + g(x0 + 1, y0 + 1) * fx) * fy
        return out
def load_glb(path):
    """→ { 块名: { P, N, UV, F, mat } }（模型坐标），材质表 [{ tex, rgb, alpha, blend, two }]"""
    import cv2
    b = open(path, "rb").read(); n = struct.unpack("<I", b[12:16])[0]; g = json.loads(b[20:20 + n]); bn = b[28 + n:]
    ty = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}; nc = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
    def acc(i):
        a = g["accessors"][i]; v = g["bufferViews"][a["bufferView"]]; t = ty[a["componentType"]]; c = nc[a["type"]]; o = v.get("byteOffset", 0) + a.get("byteOffset", 0); st = v.get("byteStride", 0); sz = np.dtype(t).itemsize * c
        if st and st != sz: r = np.lib.stride_tricks.as_strided(np.frombuffer(bn, np.uint8, offset=o, count=st * (a["count"] - 1) + sz), (a["count"], sz), (st, 1)).copy().view(t).reshape(a["count"], c)
        else: r = np.frombuffer(bn, t, offset=o, count=a["count"] * c).reshape(a["count"], c)
        if a.get("normalized"): r = r.astype(np.float32) / np.iinfo(t).max
        return r
    imgs = {}
    def img(i):
        if i not in imgs:
            v = g["bufferViews"][g["images"][i]["bufferView"]]; a = cv2.imdecode(np.frombuffer(bn, np.uint8, offset=v.get("byteOffset", 0), count=v["byteLength"]), cv2.IMREAD_UNCHANGED)
            if a.dtype == np.uint16: a = (a >> 8).astype(np.uint8)
            if a.ndim == 2: a = a[..., None].repeat(3, 2)
            al = a[..., 3:4].astype(np.float32) / 255 if a.shape[2] == 4 else np.ones(a.shape[:2] + (1,), np.float32); imgs[i] = Tex(np.concatenate([srgb2lin(a[..., 2::-1].astype(np.float32) / 255), al], 2))
        return imgs[i]
    nrm = {}
    def imgn(t):
        """法线贴图 → (x 向右, y 向上) 逐级缩小（没有就是 None）"""
        if not t: return None
        i = g["textures"][t["index"]]["source"]
        if i not in nrm: v = g["bufferViews"][g["images"][i]["bufferView"]]; a = cv2.imdecode(np.frombuffer(bn, np.uint8, offset=v.get("byteOffset", 0), count=v["byteLength"]), 1); nrm[i] = Tex((a[..., 2:0:-1].astype(np.float32) / 127.5 - 1) * float(t.get("scale", 1)))
        return nrm[i]
    mats = []
    for m in g.get("materials", []):
        p = m.get("pbrMetallicRoughness", {}); f = p.get("baseColorFactor", [1, 1, 1, 1]); t = p.get("baseColorTexture"); tr = (t or {}).get("extensions", {}).get("KHR_texture_transform")
        em = m.get("emissiveFactor", [0, 0, 0])
        mats.append(dict(name=m.get("name", ""), rgb=np.array(f[:3], np.float32), alpha=f[3], tex=img(g["textures"][t["index"]]["source"]) if t else None, uvset=(t or {}).get("texCoord", 0), tr=tr, blend=m.get("alphaMode") == "BLEND", em=em, two=m.get("doubleSided", False), nm=imgn(m.get("normalTexture")) if (m.get("normalTexture") or {}).get("texCoord", 0) == (t or {}).get("texCoord", 0) else None))
    out = {}
    def walk(i, off):
        nd = g["nodes"][i]; o = off + np.array(nd.get("translation", [0, 0, 0]), float); assert "matrix" not in nd and "rotation" not in nd and "scale" not in nd, nd.get("name")
        if "mesh" in nd:
            for p in g["meshes"][nd["mesh"]]["primitives"]:
                a = p["attributes"]; P = acc(a["POSITION"]).astype(np.float64) + o; F = acc(p["indices"]).reshape(-1, 3).astype(np.int64) if "indices" in p else np.arange(len(P)).reshape(-1, 3); mt = p.get("material", 0); u = a.get("TEXCOORD_%d" % (mats[mt]["uvset"] if mats else 0), a.get("TEXCOORD_0"))
                UV = acc(u).astype(np.float32) if u is not None else np.zeros((len(P), 2), np.float32); tr = mats[mt]["tr"] if mats else None
                if tr: UV = UV * np.array(tr.get("scale", [1, 1]), np.float32) + np.array(tr.get("offset", [0, 0]), np.float32)
                N = acc(a["NORMAL"]).astype(np.float64) if "NORMAL" in a else None; out.setdefault(nd["name"], []).append(dict(P=P, N=N, UV=UV, F=F, mat=mt))
        for c in nd.get("children", []): walk(c, o)
    for r in g["scenes"][g.get("scene", 0)]["nodes"]: walk(r, np.zeros(3))
    return out, mats or [dict(name="", rgb=np.array([.5, .5, .5], np.float32), alpha=1, tex=None, uvset=0, tr=None, blend=False, em=[0, 0, 0], two=False)]
def glb_of(kind, key):
    """元数据的键 → GLB 文件：文件名不带版本号（j20_v6 → j20.glb），按里面的块名认"""
    c = glb_of.__dict__.setdefault("c", {}).setdefault(kind, {})
    if not c:
        for f in sorted(os.listdir(f"{ROOT}/models/{kind}")):
            if f.endswith(".glb"):
                b = open(f"{ROOT}/models/{kind}/{f}", "rb").read(); n = struct.unpack("<I", b[12:16])[0]
                for nd in json.loads(b[20:20 + n])["nodes"]:
                    m = re.match(r"^[VA]_([\w-]+?)__", nd.get("name", ""))
                    if m: c.setdefault(m.group(1), f"{ROOT}/models/{kind}/{f}")
    return c.get(key)

# ---------------------------------------------------------------- 射线
class Rays:
    def __init__(self, tris):
        from embreex import rtcore_scene as s, mesh_construction as m
        self.s = s.EmbreeScene(); self.n = len(tris)
        if self.n: self.m = m.TriangleMesh(self.s, np.ascontiguousarray(tris, np.float32))
    def free(self, o, d, far):
        """没撞到东西的射线"""
        if not self.n or not len(o): return np.ones(len(o), bool)
        return self.s.run(np.ascontiguousarray(o, np.float32), np.ascontiguousarray(d, np.float32), dists=np.full(len(o), far, np.float32), query="OCCLUDED") != 0
def basis(n):
    a = np.where(np.abs(n[:, :1]) < 0.8, np.array([[1., 0, 0]]), np.array([[0, 1., 0]])); t = np.cross(n, a); t /= np.linalg.norm(t, axis=1, keepdims=True) + 1e-12; return t, np.cross(n, t)
def cosdirs(n, k, rng):
    """每个法线 k 条余弦分布的方向"""
    u = (np.arange(k)[None] + rng.random((len(n), k))) / k; v = (np.arange(k)[None] * 0.61803398875 + rng.random((len(n), 1))) % 1; r = np.sqrt(u); t, b = basis(n); z = np.sqrt(np.maximum(0, 1 - u)); c = np.cos(2 * np.pi * v) * r; s = np.sin(2 * np.pi * v) * r
    return t[:, None] * c[..., None] + b[:, None] * s[..., None] + n[:, None] * z[..., None]
def openness(R, P, n, k, far, rng, eps=0.012):
    if not len(P): return np.zeros(0)
    out = np.empty(len(P)); B = max(1, 1500000 // k)
    for i in range(0, len(P), B): d = cosdirs(n[i:i + B], k, rng); o = np.repeat(P[i:i + B] + n[i:i + B] * eps, k, 0); out[i:i + B] = R.free(o, d.reshape(-1, 3), far).reshape(-1, k).mean(1)
    return out

# ---------------------------------------------------------------- 小工具
def weld(P, tol):
    q = np.round(P / tol).astype(np.int64); _, i, inv = np.unique(q, axis=0, return_index=True, return_inverse=True); return P[i], inv.reshape(-1)
def fnormal(V, F): n = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]); a = np.linalg.norm(n, axis=1); return n / np.maximum(a, 1e-12)[:, None], a * 0.5
def lab(c):
    """线性 RGB → CIELab"""
    M = np.array([[.4124, .3576, .1805], [.2126, .7152, .0722], [.0193, .1192, .9505]], np.float32); x = np.asarray(c, np.float32) @ M.T / np.array([.9505, 1, 1.089], np.float32); f = np.where(x > 0.008856, np.cbrt(np.maximum(x, 1e-9)), 7.787 * x + 16 / 116)
    return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)
def noise3(P, f, seed=0, octv=3):
    """平滑噪声 0..1"""
    from scipy.ndimage import map_coordinates
    k = noise3.__dict__.setdefault("g", {})
    if seed not in k: k[seed] = np.random.RandomState(seed).rand(48, 48, 48).astype(np.float32)
    s = 0; a = 0
    for i in range(octv): w = 0.55 ** i; q = P * f * 2.07 ** i + 11.3 * i; s = s + w * map_coordinates(k[seed], (q % 48).T, order=1, mode="grid-wrap"); a += w
    return np.clip(0.5 + (s / a - 0.5) * 1.9, 0, 1)
def sstep(x, a, b): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

# ---------------------------------------------------------------- CSGMDL5
MAGIC = bytes.fromhex("157d2915756c35043469")
def csg5(V, N, C, F):
    """顶点、法线、颜色（sRGB 0–255）、三角形（逆时针朝外）→ MeshData2"""
    import meshoptimizer as mo
    n = len(V); assert n <= 65535 and F.min() >= 0 and F.max() < n
    I = F.reshape(-1).astype(np.uint32); D = np.empty_like(I); mo.optimize_vertex_cache(D, I, len(I), n)
    o = np.full(n, -1, np.int64); u, first = np.unique(D, return_index=True); o[u[np.argsort(first)]] = np.arange(len(u)); assert len(u) == n; I = o[D]; r = np.argsort(o); V, N, C = V[r].astype(np.float32), N[r], C[r]
    q = lambda a: ((np.round(np.clip(a, -1, 1) * 32767).astype(np.int64) + 0x7FFF) & 0xFFFF).astype("<u2").tobytes()
    ax = np.abs(N).argmax(1); sg = N[np.arange(n), ax] < 0
    # 面号 1 右 2 上 3 后 4 左 5 下 6 前；材质花纹按面号平铺，单位是格
    nid = np.select([(ax == 0) & ~sg, (ax == 1) & ~sg, (ax == 2) & ~sg, (ax == 0) & sg, (ax == 1) & sg], [1, 2, 3, 4, 5], 6).astype(np.uint8); x, y, z = V.T
    tu = np.select([nid == 3, nid == 6, nid == 1, nid == 4], [x, -x, -z, z], x); tv = np.select([nid == 5, nid == 2], [-z, z], -y); T = np.zeros((n, 3)); T[(nid == 3) | (nid == 5) | (nid == 2), 0] = 1; T[nid == 6, 0] = -1; T[nid == 1, 2] = -1; T[nid == 4, 2] = 1
    h = struct.pack("<H", n); b = [MAGIC, h, V.astype("<f4").tobytes(), h, struct.pack("<I", n * 6), q(N), h, np.concatenate([C.astype(np.uint8), np.full((n, 1), 255, np.uint8)], 1).tobytes(), h, nid.tobytes(), h, np.stack([tu, tv], 1).astype("<f4").tobytes(), h, struct.pack("<I", n * 6), q(T)]
    d = np.diff(I, prepend=0); e = bytearray()
    for v in d.tolist():
        if 0 <= v < 64: e.append(v)
        elif -64 <= v < 0: e.append(v + 128)
        else: v &= 0x7FFFFF; e += bytes((128 | v >> 16, v >> 8 & 255, v & 255))
    b += [struct.pack("<II", len(I), len(e)), bytes(e), struct.pack("<BII", 2, 0, len(I))]; return b"".join(b)
def read5(b):
    """读回来核对"""
    assert b[:10] == MAGIC; p = 10; out = {}
    def u16(): nonlocal p; v = struct.unpack_from("<H", b, p)[0]; p += 2; return v
    def arr(dt, n, c): nonlocal p; a = np.frombuffer(b, dt, n * c, p).reshape(n, c); p += a.nbytes; return a
    dq = lambda a: ((a.astype(np.int64) - 0x7FFF + 32768) % 65536 - 32768) / 32767
    out["V"] = arr("<f4", u16(), 3); n = u16(); assert struct.unpack_from("<I", b, p)[0] == n * 6; p += 4; out["N"] = dq(arr("<u2", n, 3)); out["C"] = arr("u1", u16(), 4); out["id"] = arr("u1", u16(), 1); out["T"] = arr("<f4", u16(), 2)
    n = u16(); p += 4; out["tan"] = dq(arr("<u2", n, 3)); n, ln = struct.unpack_from("<II", b, p); p += 8; d = b[p:p + ln]; p += ln; i = 0; v = 0; I = []
    while i < ln:
        c = d[i]; i += 1
        if c >= 128: c = (c - 128) << 16 | d[i] << 8 | d[i + 1]; i += 2
        elif c >= 64: c -= 128
        v = (v + c) & 0x7FFFFF; I.append(v)
    assert len(I) == n; k = b[p]; p += 1; out["mark"] = struct.unpack_from("<%dI" % k, b, p); p += 4 * k; assert p == len(b); out["F"] = np.array(I).reshape(-1, 3); return out

# ---------------------------------------------------------------- 数值循环（numba）
import numba as nb
@nb.njit(cache=True)
def _corner_normals(F, FN, FA, start, adj, cosc, nv):
    """每个三角形的每个角：同一顶点上、和本面夹角小于折角的那些面，按面积平均"""
    out = np.zeros((len(F), 3, 3))
    for f in range(len(F)):
        for c in range(3):
            v = F[f, c]; x = y = z = 0.0
            for k in range(start[v], start[v + 1]):
                g = adj[k]
                if FN[f, 0] * FN[g, 0] + FN[f, 1] * FN[g, 1] + FN[f, 2] * FN[g, 2] > cosc: a = FA[g]; x += FN[g, 0] * a; y += FN[g, 1] * a; z += FN[g, 2] * a
            l = (x * x + y * y + z * z) ** 0.5
            if l < 1e-12: x, y, z, l = FN[f, 0], FN[f, 1], FN[f, 2], 1.0
            out[f, c, 0] = x / l; out[f, c, 1] = y / l; out[f, c, 2] = z / l
    return out
@nb.njit(cache=True)
def _find(p, a):
    while p[a] != a: p[a] = p[p[a]]; a = p[a]
    return a
@nb.njit(cache=True)
def _fans(order, hk, hf, hc, F, FN, par):
    """每条边上朝向相反的两条半边配对（几个面共用一条边时挑最平的一对，不和自己的背面配）：配上的两个面共用这条边的顶点"""
    n = len(order); i = 0; used = np.zeros(n, np.bool_)
    while i < n:
        j = i
        while j < n and hk[order[j]] == hk[order[i]]: j += 1
        while True:
            best = -3.0; ba = -1; bb = -1
            for a in range(i, j):
                if used[a]: continue
                fa, ca = hf[order[a]], hc[order[a]]
                for b in range(a + 1, j):
                    if used[b]: continue
                    fb, cb = hf[order[b]], hc[order[b]]
                    if F[fa, ca] != F[fb, (cb + 1) % 3]: continue
                    if F[fa, (ca + 2) % 3] == F[fb, (cb + 2) % 3]: continue
                    d = FN[fa, 0] * FN[fb, 0] + FN[fa, 1] * FN[fb, 1] + FN[fa, 2] * FN[fb, 2]
                    if d > best: best = d; ba = a; bb = b
            if ba < 0: break
            used[ba] = used[bb] = True; fa, ca = hf[order[ba]], hc[order[ba]]; fb, cb = hf[order[bb]], hc[order[bb]]
            for x, y in ((fa * 3 + ca, fb * 3 + (cb + 1) % 3), (fa * 3 + (ca + 1) % 3, fb * 3 + cb)):
                x, y = _find(par, x), _find(par, y)
                if x != y: par[x] = y
        i = j
    for a in range(len(par)): par[a] = _find(par, a)
def fans(F, FN, nv):
    E = np.stack([F, F[:, [1, 2, 0]]], -1).reshape(-1, 2); k = np.sort(E, 1); hk = k[:, 0] * nv + k[:, 1]; hf = np.repeat(np.arange(len(F)), 3); hc = np.tile(np.arange(3), len(F)); par = np.arange(len(F) * 3); _fans(np.argsort(hk, kind="stable"), hk, hf, hc, F, FN, par); u, ix, iv = np.unique(par, return_index=True, return_inverse=True); return iv.reshape(-1, 3), F.reshape(-1)[u]
def corner_normals(F, FN, FA, nv, deg):
    k = np.argsort(F.reshape(-1), kind="stable"); start = np.zeros(nv + 1, np.int64); np.add.at(start, F.reshape(-1) + 1, 1); start = np.cumsum(start); return _corner_normals(F, FN, FA, start, k // 3, math_cos(deg), nv)
def math_cos(d): return float(np.cos(np.radians(d)))
@nb.njit(cache=True)
def _merge_corners(order, vid, CN, W, cosm):
    """同一顶点上方向差不多的角合成一个顶点：返回每个角的新顶点号、新顶点的（旧顶点, 法线）"""
    n = len(order); out = np.empty(n, np.int64); vo = np.empty(n, np.int64); no = np.zeros((n, 3)); m = 0; i = 0
    while i < n:
        j = i; v = vid[order[i]]; m0 = m
        while j < n and vid[order[j]] == v:
            c = order[j]; b = -1; bd = cosm[c]
            for q in range(m0, m):
                l = (no[q, 0] ** 2 + no[q, 1] ** 2 + no[q, 2] ** 2) ** 0.5; d = (no[q, 0] * CN[c, 0] + no[q, 1] * CN[c, 1] + no[q, 2] * CN[c, 2]) / max(l, 1e-12)
                if d > bd: bd = d; b = q
            if b < 0: b = m; vo[m] = v; m += 1
            no[b] += CN[c] * W[c]; out[c] = b; j += 1
        i = j
    for q in range(m): no[q] /= max((no[q, 0] ** 2 + no[q, 1] ** 2 + no[q, 2] ** 2) ** 0.5, 1e-12)
    return out, vo[:m], no[:m]
@nb.njit(cache=True)
def _split(F, E, mid):
    """按被选中的边（E[f, c] = 对着 c、c+1 那条边的中点新顶点号，−1 不切）切三角形"""
    out = np.empty((len(F) * 4, 3), np.int64); src = np.empty(len(F) * 4, np.int64); n = 0
    for f in range(len(F)):
        a, b, c = F[f]; x, y, z = E[f]; k = (x >= 0) + (y >= 0) + (z >= 0)
        if k == 0: out[n] = F[f]; src[n] = f; n += 1; continue
        if k == 3:
            for t in ((a, x, z), (x, b, y), (z, y, c), (x, y, z)): out[n, 0], out[n, 1], out[n, 2] = t; src[n] = f; n += 1
            continue
        if k == 1:
            while x < 0: a, b, c = b, c, a; x, y, z = y, z, x
            for t in ((a, x, c), (x, b, c)): out[n, 0], out[n, 1], out[n, 2] = t; src[n] = f; n += 1
            continue
        while z >= 0: a, b, c = b, c, a; x, y, z = y, z, x      # 转到只有 c→a 不切
        d1 = ((mid[a] - mid[y]) ** 2).sum(); d2 = ((mid[x] - mid[c]) ** 2).sum(); out[n, 0], out[n, 1], out[n, 2] = x, b, y; src[n] = f; n += 1
        if d1 < d2: q = ((a, x, y), (a, y, c))
        else: q = ((a, x, c), (x, y, c))
        for t in q: out[n, 0], out[n, 1], out[n, 2] = t; src[n] = f; n += 1
    return out[:n], src[:n]

# ---------------------------------------------------------------- 包壳：零碎、交叠、开口的零件 → 一层贴着原表面的封闭外壳
@nb.njit(cache=True, fastmath=True)
def _close(px, py, pz, P, t):
    """三角形 t 上离 p 最近的点"""
    ax, ay, az = P[t, 0]; bx, by, bz = P[t, 1]; cx, cy, cz = P[t, 2]; ux, uy, uz = bx - ax, by - ay, bz - az; vx, vy, vz = cx - ax, cy - ay, cz - az; x, y, z = px - ax, py - ay, pz - az; d1 = ux * x + uy * y + uz * z; d2 = vx * x + vy * y + vz * z
    if d1 <= 0 and d2 <= 0: return ax, ay, az
    x, y, z = px - bx, py - by, pz - bz; d3 = ux * x + uy * y + uz * z; d4 = vx * x + vy * y + vz * z
    if d3 >= 0 and d4 <= d3: return bx, by, bz
    vc = d1 * d4 - d3 * d2
    if vc <= 0 and d1 >= 0 and d3 <= 0: k = d1 / (d1 - d3 + 1e-30); return ax + k * ux, ay + k * uy, az + k * uz
    x, y, z = px - cx, py - cy, pz - cz; d5 = ux * x + uy * y + uz * z; d6 = vx * x + vy * y + vz * z
    if d6 >= 0 and d5 <= d6: return cx, cy, cz
    vb = d5 * d2 - d1 * d6
    if vb <= 0 and d2 >= 0 and d6 <= 0: k = d2 / (d2 - d6 + 1e-30); return ax + k * vx, ay + k * vy, az + k * vz
    va = d3 * d6 - d5 * d4
    if va <= 0 and d4 - d3 >= 0 and d5 - d6 >= 0: k = (d4 - d3) / (d4 - d3 + d5 - d6 + 1e-30); return bx + k * (cx - bx), by + k * (cy - by), bz + k * (cz - bz)
    q = 1.0 / (va + vb + vc); a = vb * q; b = vc * q; return ax + ux * a + vx * b, ay + uy * a + vy * b, az + uz * a + vz * b
@nb.njit(cache=True, fastmath=True)
def _splat(P, N, lo, v, band, D, T):
    """每个三角形：离它 band 以内的格子记下最近距离和三角形号"""
    dim = D.shape; I = np.zeros(3, np.int64); q = np.zeros(3)
    for t in range(len(P)):
        n = N[t]; m = 0
        for j in range(1, 3):
            if abs(n[j]) > abs(n[m]): m = j
        u = (m + 1) % 3; w = (m + 2) % 3; w0 = min(P[t, 0, w], P[t, 1, w], P[t, 2, w]) - band; w1 = max(P[t, 0, w], P[t, 1, w], P[t, 2, w]) + band; hb = band / abs(n[m])
        for jw in range(max(int((w0 - lo[w]) / v), 0), min(int((w1 - lo[w]) / v) + 1, dim[w])):
            cw = lo[w] + (jw + 0.5) * v; u0 = 1e9; u1 = -1e9; a, b = cw - band, cw + band
            for e in range(3):      # 这一条带子里三角形的左右边界
                x0, y0 = P[t, e, u], P[t, e, w]; x1, y1 = P[t, (e + 1) % 3, u], P[t, (e + 1) % 3, w]
                if y0 > y1: x0, y0, x1, y1 = x1, y1, x0, y0
                if y1 < a or y0 > b: continue
                k0 = 0.0 if y0 >= a else (a - y0) / (y1 - y0); k1 = 1.0 if y1 <= b else (b - y0) / (y1 - y0); s0 = x0 + (x1 - x0) * k0; s1 = x0 + (x1 - x0) * k1; u0 = min(u0, s0, s1); u1 = max(u1, s0, s1)
            if u1 < u0: continue
            for ju in range(max(int((u0 - band - lo[u]) / v), 0), min(int((u1 + band - lo[u]) / v) + 1, dim[u])):
                cu = lo[u] + (ju + 0.5) * v; h = P[t, 0, m] - (n[u] * (cu - P[t, 0, u]) + n[w] * (cw - P[t, 0, w])) / n[m]
                for jm in range(max(int((h - hb - lo[m]) / v), 0), min(int((h + hb - lo[m]) / v) + 1, dim[m])):
                    q[u] = cu; q[w] = cw; q[m] = lo[m] + (jm + 0.5) * v; x, y, z = _close(q[0], q[1], q[2], P, t); d = ((x - q[0]) ** 2 + (y - q[1]) ** 2 + (z - q[2]) ** 2) ** 0.5; I[u] = ju; I[w] = jw; I[m] = jm
                    if d < D[I[0], I[1], I[2]]: D[I[0], I[1], I[2]] = d; T[I[0], I[1], I[2]] = t
@nb.njit(cache=True)
def _nets(D, O, T, d, v, lo, P, kap, X):
    """外面（O）和里面的分界 → 每个跨界的小方格一个点，拉回原表面（留 kap 倍的间隙，薄板两面才不会贴死）；每条跨界的棱一个四边形"""
    nx, ny, nz = D.shape; n = 0; V = np.empty((1 << 16, 3)); c = np.zeros(3); fs = np.zeros(8)
    for i in range(nx - 1):
        for j in range(ny - 1):
            for k in range(nz - 1):
                s = 0
                for a in range(8): s += O[i + (a & 1), j + (a >> 1 & 1), k + (a >> 2)]
                if s == 0 or s == 8: continue
                for a in range(8): r = D[i + (a & 1), j + (a >> 1 & 1), k + (a >> 2)] - d; o = O[i + (a & 1), j + (a >> 1 & 1), k + (a >> 2)]; fs[a] = max(r, 1e-4) if o else (min(r, -1e-4) if r < d else -d)
                c[:] = 0; m = 0
                for a in range(8):
                    for x in range(3):
                        if a >> x & 1: continue
                        b = a | 1 << x
                        if (fs[a] > 0) == (fs[b] > 0): continue
                        t = fs[a] / (fs[a] - fs[b]); m += 1
                        for y in range(3): c[y] += (a >> y & 1) + (t if y == x else 0.0)
                p0 = lo[0] + (i + 0.5 + c[0] / m) * v; p1 = lo[1] + (j + 0.5 + c[1] / m) * v; p2 = lo[2] + (k + 0.5 + c[2] / m) * v; bd = 1e9; q0, q1, q2 = p0, p1, p2; last = -1
                for a in range(8):
                    t = T[i + (a & 1), j + (a >> 1 & 1), k + (a >> 2)]
                    if t < 0 or t == last: continue
                    last = t; x, y, z = _close(p0, p1, p2, P, t); e = (x - p0) ** 2 + (y - p1) ** 2 + (z - p2) ** 2
                    if e < bd: bd = e; q0, q1, q2 = x, y, z
                if n == len(V): W = np.empty((n * 2, 3)); W[:n] = V; V = W
                V[n, 0] = q0 + (p0 - q0) * kap; V[n, 1] = q1 + (p1 - q1) * kap; V[n, 2] = q2 + (p2 - q2) * kap; X[i, j, k] = n; n += 1
    F = np.empty((1 << 16, 3), np.int64); f = 0; g = np.zeros(4, np.int64)
    for i in range(1, nx - 1):
        for j in range(1, ny - 1):
            for k in range(1, nz - 1):
                o = O[i, j, k]
                for x in range(3):
                    if O[i + (x == 0), j + (x == 1), k + (x == 2)] == o: continue
                    if x == 0: g[0], g[1], g[2], g[3] = X[i, j - 1, k - 1], X[i, j, k - 1], X[i, j, k], X[i, j - 1, k]
                    elif x == 1: g[0], g[1], g[2], g[3] = X[i - 1, j, k - 1], X[i - 1, j, k], X[i, j, k], X[i, j, k - 1]
                    else: g[0], g[1], g[2], g[3] = X[i - 1, j - 1, k], X[i, j - 1, k], X[i, j, k], X[i - 1, j, k]
                    if o: g[1], g[3] = g[3], g[1]
                    if f + 2 > len(F): W2 = np.empty((f * 2, 3), np.int64); W2[:f] = F[:f]; F = W2
                    if ((V[g[0]] - V[g[2]]) ** 2).sum() <= ((V[g[1]] - V[g[3]]) ** 2).sum(): F[f] = g[0], g[1], g[2]; F[f + 1] = g[0], g[2], g[3]
                    else: F[f] = g[0], g[1], g[3]; F[f + 1] = g[1], g[2], g[3]
                    f += 2
    return V[:n], F[:f]
@nb.njit(cache=True, fastmath=True)
def _samp(V, F, FN, ti, B, lo, v, T, P, N):
    """壳上的点 → 原表面上最近的点（先认朝向相同的那一层）、三角形号、重心坐标、要不要翻面"""
    n = len(ti); Q = np.empty((n, 3)); I = np.empty(n, np.int64); W = np.empty((n, 3)); S = np.empty(n, np.bool_); dim = T.shape
    for s in range(n):
        f = F[ti[s]]; p = B[s, 0] * V[f[0]] + B[s, 1] * V[f[1]] + B[s, 2] * V[f[2]]; g = FN[ti[s]]; best = 1e9; last = -1; h = np.empty(3, np.int64)
        for x in range(3): h[x] = min(max(int((p[x] - lo[x]) / v - 0.5), 0), dim[x] - 2)
        for a in range(8):
            t = T[h[0] + (a & 1), h[1] + (a >> 1 & 1), h[2] + (a >> 2)]
            if t < 0 or t == last: continue
            last = t; x, y, z = _close(p[0], p[1], p[2], P, t); c = N[t, 0] * g[0] + N[t, 1] * g[1] + N[t, 2] * g[2]; d = ((x - p[0]) ** 2 + (y - p[1]) ** 2 + (z - p[2]) ** 2) ** 0.5 + 0.5 * v * (1 - abs(c)) + (0.04 * v if c < 0 else 0.0)
            if d < best: best = d; Q[s, 0] = x; Q[s, 1] = y; Q[s, 2] = z; I[s] = t; S[s] = c < 0
        t = I[s]
        if best > 1e8: I[s] = -1; continue
        e0 = P[t, 1] - P[t, 0]; e1 = P[t, 2] - P[t, 0]; e2 = Q[s] - P[t, 0]; a00 = (e0 * e0).sum(); a01 = (e0 * e1).sum(); a11 = (e1 * e1).sum(); b0 = (e2 * e0).sum(); b1 = (e2 * e1).sum(); k = a00 * a11 - a01 * a01
        u = min(max((a11 * b0 - a01 * b1) / max(k, 1e-30), 0.0), 1.0); w = min(max((a00 * b1 - a01 * b0) / max(k, 1e-30), 0.0), 1.0); W[s, 0] = max(1 - u - w, 0.0); W[s, 1] = u; W[s, 2] = w
    return Q, I, W, S
def wrap(P, v, d=None, kap=None, dens=0, rng=None):
    """三角形堆 → 贴着外表面的封闭外壳；比 2d 窄的缝会合上。dens > 0：每平方格撒这么多点 → (原表面上的点, 原三角形号, 重心坐标, 翻面, 朝外的面法线)"""
    from scipy.ndimage import label
    d = d or v * 0.9; kap = kap or min(0.3, 0.015 / d); band = d + v * 1.8; n = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]); a = np.linalg.norm(n, axis=1); k = np.where(a > 1e-9)[0]; P = P[k]; n = n[k] / a[k][:, None]; lo = P.reshape(-1, 3).min(0) - band - v * 2; hi = P.reshape(-1, 3).max(0) + band + v * 2; dim = np.ceil((hi - lo) / v).astype(int) + 1
    D = np.full(dim, 1e3, np.float32); T = np.full(dim, -1, np.int32); _splat(np.ascontiguousarray(P), np.ascontiguousarray(n), lo, v, band, D, T); L, _ = label(D > d); O = L == L[0, 0, 0]; del L; X = np.full(dim, -1, np.int32); P = np.ascontiguousarray(P); V, F = _nets(D, O, T, d, v, lo, P, kap, X)
    if not dens: return V, F
    del D, O, X; fn, fa = fnormal(V, F); m = max(int(fa.sum() * dens), 200); c = np.cumsum(fa); ti = np.minimum(np.searchsorted(c, (np.arange(m) + rng.random(m)) / m * c[-1]), len(F) - 1); u = rng.random((m, 2)); fl = u.sum(1) > 1; u[fl] = 1 - u[fl]; Q, I, W, S = _samp(V, F, fn, ti, np.stack([1 - u.sum(1), u[:, 0], u[:, 1]], 1), lo, v, T, P, n); g = I >= 0; I = I[g]; S = S[g]; return V, F, (Q[g], k[I], W[g], S, n[I] * np.where(S, -1, 1)[:, None])

# ---------------------------------------------------------------- 归并
MOVING = re.compile(r"^(Can|Canopy|Bay|GDoor|Gear|Ail|Elv|Flp|Rud|Fin|Stab|Tip|Fold|Rotor|TRotor|Prop|Gun|Leg|W\d|Rws|Agl|Turret|Pit|Slat|Brk|Noz|Pet)")
def collect(kind, key):
    """→ 三角形表 S（每个三角形的位置、贴图坐标、材质、组号）、组表 G"""
    info = meta(kind)["m"][key]; blk, mats = load_glb(glb_of(kind, key)); pre = ("V_" if kind == "veh" else "A_") + key + "__"; rep = set()
    for p in info["parts"].values(): rep |= set((p.get("rep") or {}).values())
    keep = set(info.get("glow") or {}); G = {}; T = []
    for name, p in info["parts"].items():
        k = p.get("k"); g = p["g"]
        if pre + name not in blk or name in rep or p.get("old") or k in ("cav", "int", "era"): continue
        a = p.get("a"); clear = a is not None and a < 0.97; gk = [g, p.get("w"), k if k in ("radar", "erag", "glass") else None, p.get("eg"), p.get("eo"), p.get("mk"), p.get("mi"), p.get("lg"), p.get("lk")]
        if clear or k == "glass": gk += ["a", round(a or 0.35, 2)]
        if name in keep or k == "radar" or key in ("tvc", "aft"): gk += [name]
        gk = tuple(gk); q = G.setdefault(gk, dict(id=len(G), g=g, src=[], name=name if (name in keep or key in ("tvc", "aft")) else None, clear=clear or k == "glass", glow=name in keep)); q["src"].append((name, p)); q.setdefault("p", {k: v for k, v in p.items() if k not in ("c", "s", "col", "met", "rep", "c0", "s0", "k", "m") or (k == "k" and v in ("radar", "erag", "glass"))})
        if k == "erag" and "eg" in p: pass
        if clear or k == "glass": q["a"] = a
        for r in blk[pre + name]:
            F = r["F"]; T.append(dict(P=r["P"][F], UV=r["UV"][F], M=np.full(len(F), r["mat"]), G=np.full(len(F), q["id"])))
    S = {k: np.concatenate([t[k] for t in T]) for k in T[0]}; n, a = fnormal(S["P"].reshape(-1, 3), np.arange(len(S["P"]) * 3).reshape(-1, 3)); ok = a > 1e-7
    # 重复的面（两块一模一样叠着的）只留一份
    c = np.sort(np.round(S["P"] / 0.002).astype(np.int64) @ np.array([73856093, 19349663, 83492791]), 1); c = np.concatenate([c, S["G"][:, None], (np.round(n * 2).astype(np.int64) @ np.array([25, 5, 1]))[:, None]], 1); _, i = np.unique(c, axis=0, return_index=True); d = np.zeros(len(c), bool); d[i] = True; ok &= d
    S = {k: v[ok] for k, v in S.items()}; S["n"] = n[ok]; S["area"] = a[ok]; S["T"] = np.zeros(ok.sum(), bool)
    return info, S, list(G.values()), mats
def comps(P, tol=0.002):
    """三角形 → 连在一起的块号、每块的外框"""
    from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
    W, i = weld(P.reshape(-1, 3), tol); F = i.reshape(-1, 3); E = np.concatenate([F[:, :2], F[:, 1:]]); n, l = connected_components(coo_matrix((np.ones(len(E)), (E[:, 0], E[:, 1])), shape=(len(W), len(W))), directed=False); lo = np.full((n, 3), 1e9); hi = -lo; np.minimum.at(lo, l, W); np.maximum.at(hi, l, W); return l[F[:, 0]], lo, hi
def track(S, G, log):
    """整条履带是几百上千个小件拼的：认出来，单独包一层壳（一件件减面会剩一排棍子）"""
    B = [q["id"] for q in G if q["g"] == "Body" and q["p"].get("k") is None and not q["clear"]]; k = np.where(np.isin(S["G"], B))[0]
    if not len(k): return
    l, lo, hi = comps(S["P"][k]); d = np.linalg.norm(hi - lo, axis=1); nt = np.bincount(l, minlength=len(lo)); sig = np.round(np.sort(hi - lo, 1) / 0.06).astype(int); u, iv, cn = np.unique(np.concatenate([sig, nt[:, None]], 1), axis=0, return_inverse=True, return_counts=True); iv = iv.reshape(-1); ok = np.zeros(len(u), bool)
    for c in np.where(cn >= 36)[0]:
        m = iv == c
        if 0.15 < np.median(d[m]) < 3.0 and lo[m][:, 1].min() < 0.9 and np.ptp((lo[m][:, 2] + hi[m][:, 2]) / 2) > 8: ok[c] = True
    ch = ok[iv]
    if ch.sum() < 60: return
    # 挤在同一条带子里的其它小件（导向齿、不对称的那几种）也算
    from scipy.spatial import cKDTree; c = (lo + hi) / 2; dd, _ = cKDTree(c[ch]).query(c); ch |= (d < 2.2) & (dd < 0.45) & (lo[:, 1] < lo[ch][:, 1].max() + 0.5); S["T"][k[ch[l]]] = True; log(f"履带：{ch.sum()} 个小件 {S['T'].sum()} 面")
def rotY(P, piv, deg):
    c, s = np.cos(np.radians(deg)), np.sin(np.radians(deg)); Q = P - piv; return np.stack([Q[..., 0] * c + Q[..., 2] * s, Q[..., 1], -Q[..., 0] * s + Q[..., 2] * c], -1) + piv
TRACK = np.array([0.036, 0.034, 0.030], np.float32)
def shells(kind, info, S, G, mats, skip, mul, rng, log):
    """每组包一层壳、去掉外面看不见的部分 → [(组号, 顶点, 面, 误差倍数, 每个顶点看得见的程度)]，取色点"""
    veh = kind == "veh"; Q = []; gn = [q["g"] for q in G]; C = []; t0 = time.time(); tot = 0
    for q in G:
        i = q["id"]; m = S["G"] == i
        if i in skip or not m.any(): continue
        if q["clear"] or q["glow"]:      # 玻璃、灯条是单层的：不包壳，减完面再补背面；灯条贴在机身上，垫高一点
            P = S["P"][m]; W, inv = weld(P.reshape(-1, 3), 0.002); F = tidy(inv.reshape(-1, 3)); fn, _ = fnormal(W, F); F, vo = fans(F, fn, len(W)); V = W[vo]; fn, fa = fnormal(V, F); n = np.zeros_like(V); np.add.at(n, F.reshape(-1), np.repeat(fn * fa[:, None], 3, 0)); n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12; Q.append((i, V, F, "glass", n if q["glow"] else n * 0)); k = np.where(m)[0]; k = np.repeat(k, 6); b = rng.dirichlet((1, 1, 1), len(k)); p = (S["P"][k] * b[..., None]).sum(1); C += [(p, k, b, np.full(len(k), x), S["n"][k] * (-1 if x else 1), S["n"][k] * (-1 if x else 1)) for x in (False, True)]; continue
        for sel, trk in ((m & ~S["T"], 0), (m & S["T"], 1)):
            if not sel.any(): continue
            k = np.where(sel)[0]; P = S["P"][k]; W, inv = weld(P.reshape(-1, 3), 0.002); F = inv.reshape(-1, 3); fn, fa = fnormal(W, F); CN = corner_normals(F, fn, fa, len(W), 38); e = np.linalg.norm(np.ptp(W, axis=0)); v = 0.06 if trk else max(e / (450 if veh else 700), 0.028); V, F, (p, ti, b, fl, n) = wrap(P, v, 0.075 if trk else None, dens=min(150, 1.0 / v ** 2), rng=rng); tot += len(F)
            nn = (CN[ti] * b[..., None]).sum(1) * np.where(fl, -1, 1)[:, None]; nn /= np.linalg.norm(nn, axis=1, keepdims=True) + 1e-9; bad = (nn * n).sum(1) < 0.3; nn[bad] = n[bad]; C.append((p, k[ti], b, fl, nn, n)); c = mul(q, trk); V, F = compact(V, tidy(simplify(V, F, 0.008 * min(MUL[c], 1), False))); Q.append((i, V, F, c, None))
    log(f"包壳 {tot} 面，{time.time() - t0:.1f}s"); Q1 = Q; Q = [q for q in Q if q[4] is None]; off = np.cumsum([0] + [len(q[1]) for q in Q]); V = np.concatenate([q[1] for q in Q]); F = np.concatenate([q[2] + o for q, o in zip(Q, off)]); g = np.concatenate([np.full(len(q[1]), q[0]) for q in Q]); fn, fa = fnormal(V, F); n = np.zeros_like(V); np.add.at(n, F.reshape(-1), np.repeat(fn * fa[:, None], 3, 0)); n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12; vis = np.zeros(len(V), bool); op = np.zeros(len(V), np.float32)
    alone = np.array([bool(re.match(r"^(W\d|Gun|RwsGun|Agl|Leg)", x)) if veh else bool(MOVING.match(x)) or bool(info.get("surf", {}).get(x)) for x in gn]); gg = np.array(gn, object)
    def look(R, k, p, nn, r):
        for j in range(0, len(k), 60000): d = cosdirs(nn[j:j + 60000], r, rng); f = R.free(np.repeat(p[j:j + 60000] + nn[j:j + 60000] * 0.02, r, 0), d.reshape(-1, 3), 80.0).reshape(-1, r); vis[k[j:j + 60000]] |= f.any(1); op[k[j:j + 60000]] = np.maximum(op[k[j:j + 60000]], (f * np.where(d[..., 1] > -0.08, 1, 0.3 if veh else 1)).mean(1))
    if veh:
        tur = np.array([bool(re.match(r"^(Turret|Gun|Rws)", x)) for x in gn])[g]; piv = vec(info["tur"]) if info.get("tur") else np.zeros(3)
        for yaw in ((0, 90, 180, 270) if tur.any() else (0,)):
            W = V.copy(); wn = n.copy(); W[tur] = rotY(V[tur], piv, yaw); wn[tur] = rotY(n[tur], np.zeros(3), yaw); R = Rays(W[F]); k = np.where(~alone[g] & ~vis)[0]; look(R, k, W[k], wn[k], 20)
    else: k = np.where(~alone[g])[0]; R = Rays(V[F[~alone[g[F[:, 0]]]]]); look(R, k, V[k], n[k], 32)
    for x in np.unique(gg[alone]): k = np.where(alone[g] & (gg[g] == x))[0]; m = alone[g[F[:, 0]]] & (gg[g[F[:, 0]]] == x); look(Rays(V[F[m]]), k, V[k], n[k], 24)
    for _ in range(2): vis[F[vis[F].any(1)].reshape(-1)] = True
    keep = vis[F].all(1); out = []; fg = np.searchsorted(off, F[:, 0], side="right") - 1
    for j, q in enumerate(Q):
        f = F[keep & (fg == j)] - off[j]
        if len(f): u, h = np.unique(f, return_inverse=True); out.append((q[0], q[1][u], h.reshape(-1, 3), q[3], op[u + off[j]]))
    out += [(*q[:4], np.concatenate([np.ones((len(q[1]), 1), np.float32), q[4].astype(np.float32)], 1)) for q in Q1 if q[4] is not None]; log(f"看得见 {keep.sum()} / {len(F)} 面，{time.time() - t0:.1f}s"); return out, [np.concatenate(x) for x in zip(*C)]

# ---------------------------------------------------------------- 一辆
def simplify(V, F, err, prune=True, lock=None):
    import meshoptimizer as mo
    if not len(F): return F
    if lock is not None:      # 包装库这个函数的参数类型没写全，直接调
        from ctypes import c_float, c_size_t, c_uint, c_ubyte, POINTER, byref; f = mo.simplifier.lib.meshopt_simplifyWithAttributes; P = lambda a, t: a.ctypes.data_as(POINTER(t)); f.restype = c_size_t; f.argtypes = [POINTER(c_uint), POINTER(c_uint), c_size_t, POINTER(c_float), c_size_t, c_size_t, POINTER(c_float), c_size_t, POINTER(c_float), c_size_t, POINTER(c_ubyte), c_size_t, c_float, c_uint, POINTER(c_float)]
        I = np.ascontiguousarray(F.reshape(-1), np.uint32); D = np.empty_like(I); V = np.ascontiguousarray(V, np.float32); A = np.zeros(len(V), np.float32); w = np.zeros(1, np.float32); L = np.ascontiguousarray(lock, np.uint8); n = f(P(D, c_uint), P(I, c_uint), len(I), P(V, c_float), len(V), 12, P(A, c_float), 4, P(w, c_float), 0, P(L, c_ubyte), 0, float(err), mo.SIMPLIFY_ERROR_ABSOLUTE, None); return D[:n].reshape(-1, 3).astype(np.int64)
    I = F.reshape(-1).astype(np.uint32); D = np.empty_like(I); n = mo.simplify(D, I, np.ascontiguousarray(V, np.float32), len(I), len(V), target_index_count=0, target_error=float(err), options=mo.SIMPLIFY_ERROR_ABSOLUTE | (mo.SIMPLIFY_PRUNE if prune else 0)); return D[:n].reshape(-1, 3).astype(np.int64)
class Cloud:
    """原表面撒的点：颜色、法线、漆色号；按位置和朝向取平均"""
    def __init__(self, P, N, FN, C): from scipy.spatial import cKDTree; self.P, self.N, self.FN, self.C = P, N, FN, C; self.t = cKDTree(P)
    def near(self, q, n, k, sig, cosm=0.5):
        d, i = self.t.query(q, k=k, workers=4); w = np.exp(-0.5 * (d / sig) ** 2) + 1e-6; w *= np.maximum((self.FN[i] * n[:, None]).sum(-1) - cosm, 0) + 1e-5; return i, w / w.sum(1, keepdims=True)
def prep(kind, key, rng, log, t0):
    """前半段（包壳、取色，和预算无关，可以存起来）"""
    cf = os.environ.get("EMBED_CACHE") and f"{os.environ['EMBED_CACHE']}/{kind}_{key}.pkl"; import pickle
    if cf and os.path.exists(cf): D = pickle.load(open(cf, "rb"))
    else:
        info, S, G, mats = collect(kind, key); veh = kind == "veh"
        if veh: track(S, G, log)
        # 一样的车轮只存一份（另一边转半圈用）
        share = {}; refs = []; whl = [bool(re.match(r"^W\d", q["g"])) for q in G]
        for q in G:
            v = S["P"][S["G"] == q["id"]].reshape(-1, 3)
            if not len(v): q["dead"] = True; continue
            q["mid"] = (v.min(0) + v.max(0)) / 2
            if whl[q["id"]]:
                w = weld(v, 0.01)[0]; sd = 1 if q["mid"][0] >= 0 else -1; h = wheel_sig(w, sd); sz = np.ptp(w, axis=0)
                for r, (h2, sz2, sd2) in refs:
                    if np.abs(h - h2).sum() < 0.12 and np.abs(sz - sz2).max() < 0.05: share[q["id"]] = (r, sd != sd2); break
                else: refs.append((q["id"], (h, sz, sd)))
        def mul(q, trk): return "trk" if trk else "whl" if whl[q["id"]] else "gun" if q["g"].startswith("Gun") else "pit" if q["g"].startswith("Pit") else "main"
        parts, (sP, k, b, fl, sN, sF) = shells(kind, info, S, G, mats, share, mul, rng, log); parts = [(i, v.astype(np.float32), f.astype(np.int32), c, w) for i, v, f, c, w in parts]
        # 取色
        sUV = (S["UV"][k] * b[..., None]).sum(1); sC = np.zeros((len(k), 3), np.float32); step = min(150, 450) ** -0.5; UV = S["UV"]; uva = np.abs((UV[:, 1, 0] - UV[:, 0, 0]) * (UV[:, 2, 1] - UV[:, 0, 1]) - (UV[:, 2, 0] - UV[:, 0, 0]) * (UV[:, 1, 1] - UV[:, 0, 1])) * 0.5; M = S["M"][k]
        for m in np.unique(M):
            j = np.where(M == m)[0]; mt = mats[m]
            if mt["tex"] is None: sC[j] = mt["rgb"]
            else: h, w = mt["tex"].m[0].shape[:2]; lod = np.log2(np.maximum(np.sqrt(uva[k[j]] / np.maximum(S["area"][k[j]], 1e-9) * h * w) * step, 1e-3)); sC[j] = mt["tex"].get(sUV[j], np.maximum(lod, 0))[:, :3] * mt["rgb"]
        sC[S["T"][k]] = TRACK; D = dict(cl=[x.astype(np.float32) for x in (sP, sN, sF, sC)], g=S["G"][k].astype(np.int32), trk=S["T"][k], info=info, G=G, share=share, parts=parts)
        if cf: pickle.dump(D, open(cf, "wb"))
    return D
def bake(kind, key, budget, log=print):
    t0 = time.time(); rng = np.random.default_rng(7); D = prep(kind, key, rng, log, t0); CL = Cloud(*D["cl"]); CL.G = D["g"]; CL.trk = D["trk"]; log(f"{len(CL.P)} 点，{time.time() - t0:.1f}s"); pal, CL.L = palette(CL, log); return finish(kind, key, D["info"], D["G"], D["share"], D["parts"], CL, pal, budget, rng, log, t0)
def palette(CL, log):
    """把表面颜色聚成几种漆色：边界清楚的才算两种漆（迷彩、标志、黑色件）；慢慢过渡、色相又一样的（脏、明暗）归一种"""
    import cv2
    n = len(CL.P); rng = np.random.default_rng(3); ok = np.where(~CL.trk)[0]; sub = rng.choice(ok, min(len(ok), 60000), replace=False); d, i = CL.t.query(CL.P[sub], k=12, workers=4); L = lab(CL.C); Ls = L[i].mean(1); sd = np.linalg.norm(L[i] - Ls[:, None], axis=2).mean(1); sc = np.array([0.6, 1.3, 1.3], np.float32)
    X = (Ls * sc).astype(np.float32)[sd <= np.percentile(sd, 55)]; cv2.setRNGSeed(5); _, l, c = cv2.kmeans(X, 9, None, (3, 60, 0.05), 3, cv2.KMEANS_PP_CENTERS)      # 只拿颜色均匀的地方聚类，交界处的混色不算一种漆
    def assign(X): return np.concatenate([((x[:, None] - c[None]) ** 2).sum(-1).argmin(1) for x in np.array_split(X, max(1, len(X) // 100000))])
    XA = (L * sc).astype(np.float32); la = assign(XA); r = np.linalg.norm(XA - c[la], axis=1); odd = np.where((r > 24) & ~CL.trk)[0]
    if len(odd) > 60: q = odd[rng.choice(len(odd), min(len(odd), 20000), replace=False)]; _, l2, c2 = cv2.kmeans(XA[q], min(4, len(q) // 25), None, (3, 40, 0.05), 3, cv2.KMEANS_PP_CENTERS); c = np.concatenate([c, c2]); la = assign(XA)
    K = len(c); cnt = np.bincount(la[ok], minlength=K).astype(float); par = list(range(K)); cc = c / sc
    def root(a):
        while par[a] != a: a = par[a]
        return a
    # 紧挨着的两点（7 个最近的）各属一种：颜色一步跨到位 = 漆的边界；只跨一部分 = 慢慢过渡
    ok = d[:, 1:8] < 0.05 + 1.6 * np.median(d[:, 3]); a = np.repeat(sub, 7)[ok.reshape(-1)]; j = i[:, 1:8].reshape(-1)[ok.reshape(-1)]; H = cc[:, 1:] / (cc[:, :1] + 16); mem = {k: [k] for k in range(K)}
    while True:
        rs = [k for k in range(K) if par[k] == k and cnt[k] > 0]; best = None; rl = np.array([root(k) for k in range(K)]); A, B = rl[la[a]], rl[la[j]]
        for x in range(len(rs)):
            for y in range(x + 1, len(rs)):
                p, q = rs[x], rs[y]; D = np.linalg.norm(cc[p] - cc[q])
                if D < 9: v = D / 100
                else:
                    if D > 45 or max(np.linalg.norm(H[x] - H[y]) for x in mem[p] for y in mem[q]) > 0.22: continue      # 色相要两两都接近，免得经过中间色一路串起来
                    m = ((A == p) & (B == q)) | ((A == q) & (B == p))
                    if m.sum() < 60: continue
                    v = np.median(np.abs((L[j[m]] - L[a[m]]) @ ((cc[q] - cc[p]) / D))) / D
                    if v > 0.76: continue
                if best is None or v < best[0]: best = (v, p, q)
        if best is None: break
        _, p, q = best; cc[p] = (cc[p] * cnt[p] + cc[q] * cnt[q]) / (cnt[p] + cnt[q]); cnt[p] += cnt[q]; par[q] = p; mem[p] += mem[q]
    rt = np.array([root(k) for k in range(K)]); u, lb = np.unique(rt[la], return_inverse=True); pal = np.stack([CL.C[lb == k].mean(0) for k in range(len(u))]); log("漆色 " + " ".join("#%02x%02x%02x:%.0f%%" % (*np.round(lin2srgb(p) * 255).astype(int), 100 * (lb == k).mean()) for k, p in enumerate(pal))); return pal, lb
MUL = dict(main=1.0, trk=1.6, whl=0.4, gun=0.35, pit=0.6, glass=0.8); DUST = np.array([0.42, 0.31, 0.195]); MATK = dict(veh=0.747, air=0.638)      # 沙尘的颜色；Concrete / Rubber 自己那层底色的平均亮度（先除掉，摆进游戏才是想要的颜色）
def wheel_sig(V, side):
    c = (V.min(0) + V.max(0)) / 2; q = V - c; return np.histogram2d(q[:, 0] * side, np.hypot(q[:, 1], q[:, 2]), bins=(10, 10), range=((-1.4, 1.4), (0, 2.0)))[0] / max(len(V), 1)
def tidy(F): return F[(F[:, 0] != F[:, 1]) & (F[:, 1] != F[:, 2]) & (F[:, 2] != F[:, 0])]
def compact(V, F): u, i = np.unique(F, return_inverse=True); return V[u], i.reshape(-1, 3)
def finish(kind, key, info, G, share, parts, CL, pal, budget, rng, log, t0):
    from scipy.spatial import cKDTree
    veh = kind == "veh"; K = len(pal); CL.t = cKDTree(np.concatenate([CL.P, CL.G[:, None] * 500.0], 1)); whl = [bool(re.match(r"^W\d", q["g"])) for q in G]
    def near(q, n, g, k, sig, cosm=0.5):
        d, i = CL.t.query(np.concatenate([q, g[:, None] * 500.0], 1), k=k, workers=4); w = np.exp(-0.5 * (d / sig) ** 2) + 1e-9; w = w * (np.maximum((CL.FN[i] * n[:, None]).sum(-1) - cosm, 0) + 1e-4); return i, w / w.sum(1, keepdims=True)
    # —— 减面：整辆车一个误差，凑到顶点预算的一半
    parts = [(i, v.astype(float), f.astype(np.int64), c, w) for i, v, f, c, w in parts]
    def one(v, f, w, e):
        """藏着的地方（底下、夹缝里）先用大一些的误差减"""
        if w.ndim == 2: v, f = compact(v + w[:, 1:] * 0.03, tidy(simplify(v, f, e, False))); return np.concatenate([v, v]), np.concatenate([f, f[:, ::-1] + len(v)])
        for t, m in ((0.07, 3.5), (0.2, 1.8)):
            if (w < t).any(): f = simplify(v, f, e * m, lock=w >= t)
        return compact(v, tidy(simplify(v, f, e)))
    def run(err): return [(i, *one(v, f, w, {"whl": max(err * MUL["whl"], 0.02), "gun": max(err * MUL["gun"], 0.012), "trk": min(err * MUL["trk"], 0.11)}.get(c, err * MUL[c]))) for i, v, f, c, w in parts]
    def corners(R):
        off = 0; V = []; F = []; g = []
        for i, v, f in R:
            if len(f): V.append(v); F.append(f + off); g.append(np.full(len(v), i)); off += len(v)
        V, F, g = np.concatenate(V), np.concatenate(F), np.concatenate(g); fn, fa = fnormal(V, F); F = F[fa > 1e-6]; fn, fa = fnormal(V, F); cen = V[F].mean(1)[:, None]; q = V[F]; dl = cen - q; ln = np.linalg.norm(dl, axis=2, keepdims=True); q = q + dl * np.minimum(0.15, 0.12 / np.maximum(ln, 1e-6)); nn = np.repeat(fn, 3, 0); i, w = near(q.reshape(-1, 3), nn, np.repeat(g[F[:, 0]], 3), 10, 0.08, 0.6)
        cn = (CL.N[i] * w[..., None]).sum(1); cn /= np.linalg.norm(cn, axis=1, keepdims=True) + 1e-9; bad = (cn * nn).sum(1) < 0.45; cn[bad] = nn[bad]; vid = F.reshape(-1); sz = np.repeat(np.sqrt(fa), 3); c2v, vo, no = _merge_corners(np.lexsort((-sz, vid)), vid, cn, sz ** 2 + 1e-9, np.cos(np.radians(np.interp(sz, [0.12, 0.7], [55, 22])))); return V, F, g, c2v.reshape(-1, 3), vo, no
    lo, hi = 0.001, 1.5; want = budget * 0.5
    for _ in range(9):
        mid = (lo * hi) ** 0.5; R = run(mid); nt = sum(len(f) for i, _, f in R if not whl[i])
        if nt > want * 0.95: lo = mid
        else: hi = mid
    err = hi; X = corners(run(err))
    for _ in range(3):
        r = (~np.array(whl)[X[2][X[4]]]).sum() / want
        if 0.9 < r < 1.08: break
        err *= r ** 0.9; X = corners(run(err))
    V, F, g, SF, vo, no = X; g_F = F; log("各组 " + " ".join(f"{q['g']}{q['p'].get('eg') or ''}:{(X[2][X[1][:, 0]] == q['id']).sum()}" for q in G if (X[2][X[1][:, 0]] == q["id"]).any())); log(f"误差 {err:.3f} 格：{len(F)} 面 {len(vo)} 顶点，{time.time() - t0:.1f}s")
    VP = V[vo]; VN = no; VG = g[vo]; PI = vo.copy(); F = SF; npos = len(V)
    # —— 明暗
    gn = np.array([q["g"] for q in G], object); tg = np.array([bool(re.match(r"^(Turret|Gun|Rws)", x)) for x in gn]); solo = np.array([bool(re.match(r"^(W\d|Rotor|TRotor|Prop|Pit)", x)) for x in gn]); occ = [(i, v[f]) for i, v, f, c, w in parts if c != "glass"]; base = np.concatenate([p for i, p in occ if veh or not solo[i]]); bt = np.concatenate([np.full(len(p), i) for i, p in occ if veh or not solo[i]])
    if veh: gy = -0.05; big = 60.0; gp = np.array([[[-big, gy, -big], [-big, gy, big], [big, gy, big]], [[-big, gy, -big], [big, gy, big], [big, gy, -big]]]); RA = Rays(np.concatenate([base, gp])); RH = Rays(np.concatenate([base[~tg[bt]], gp]))
    else: RA = Rays(base); RH = None
    RS = {j: Rays(np.concatenate([p for i, p in occ if i == j])) for j in {i for i, _ in occ if solo[i]}}
    def ao(p, n, g):
        o = np.ones(len(p)); m = solo[g]; k = np.where(~m)[0]; o[k] = openness(RA, p[k], n[k], 64, 4.0, rng, 0.10)
        if RH is not None:
            h = np.where(~m & ~tg[g] & (p[:, 1] > 2.5))[0]; o[h] = 0.5 * o[h] + 0.5 * openness(RH, p[h], n[h], 64, 4.0, rng, 0.10)
        for i in np.unique(g[m]): k = np.where(g == i)[0]; o[k] = openness(RS[i], p[k], n[k], 48, 3.0, rng, 0.03) if i in RS else 1
        return o
    wh = np.array(whl); cl = np.array([q["clear"] for q in G]); glow = np.array([q["glow"] for q in G])
    def member(p, n, g):
        """这一点属于各种漆的程度"""
        i, w = near(p, n, g, 40, 0.24, 0.3); l = CL.L[i]; r = np.arange(len(p))[:, None].repeat(40, 1); M = np.zeros((len(p), K)); np.add.at(M, (r, l), w)
        if rare.any(): i, l, r = i[:, :10], l[:, :10], r[:, :10]; d = np.linalg.norm(CL.P[i] - p[:, None], axis=2); w = np.exp(-0.5 * (d / 0.07) ** 2) * (np.maximum((CL.FN[i] * n[:, None]).sum(-1) - 0.3, 0) + 1e-4); w /= w.sum(1, keepdims=True); m = np.zeros((len(p), K)); np.add.at(m, (r, l), w); M = np.where(rare, m * 1.15, M * (1 - np.minimum(m[:, rare].sum(1), 1))[:, None])
        return M
    def shade(p, n, g, l):
        i, w = near(p, n, g, 14, 0.12, 0.3); w = w * (CL.L[i] == l[:, None]); s = w.sum(1); c = np.where(s[:, None] > 1e-3, (CL.C[i] * w[..., None]).sum(1) / np.maximum(s, 1e-9)[:, None], pal[l]); a = ao(p, n, g); c = c * (0.93 + 0.14 * noise3(p, 0.45, 1))[:, None]
        if veh:
            up = sstep(n[:, 1], 0.35, 0.95) * (0.10 + 0.26 * noise3(p, 0.8, 2)); low = (1 - sstep(p[:, 1], 0.8, 5.2)) * (0.16 + 0.42 * noise3(p, 1.1, 3)); cre = np.clip(0.75 - a, 0, 1) * 0.35; d = 1 - (1 - up) * (1 - low) * (1 - cre); d = np.where(wh[g], 0.34 + 0.22 * noise3(p, 1.6, 4), d); c = c * (1 - d[:, None]) + DUST * d[:, None]
        k = 0.36 + 0.64 * np.clip(a / 0.92, 0, 1) if veh else 0.45 + 0.55 * np.clip(a / 0.92, 0, 1); c = np.where((cl | glow)[g][:, None], c, c * k[:, None]); return np.clip(c / MATK[kind], 0, 1)
    nwh = wh[VG].sum(); rare = np.bincount(CL.L, minlength=K) < 0.015 * len(CL.L); ML = member(VP, VN, VG); L = ML.argmax(1); q = V[g_F]; small = np.linalg.norm(q - q[:, [1, 2, 0]], axis=2).max(1) < 0.5; COL = shade(VP, VN, VG, L); LP = lab(np.clip(pal, 0, 1)); npass = 0; many = K > 1
    # —— 细分：漆色交界、明暗变化大的边
    while npass < 14:
        npass += 1; E = np.stack([F, F[:, [1, 2, 0]]], -1).reshape(-1, 2); pk = np.sort(PI[E], 1); key1 = pk[:, 0] * (npos + 1) + pk[:, 1]; uk, ix, iv = np.unique(key1, return_index=True, return_inverse=True); a, b = E[ix].T; ln = np.linalg.norm(VP[a] - VP[b], axis=1); mp = (VP[a] + VP[b]) / 2; mn = VN[a] + VN[b]; mn /= np.linalg.norm(mn, axis=1, keepdims=True) + 1e-9; can = ln > 0.24
        mixed = (L[a] != L[b]) & ~small[ix // 3]; cost = len(VP) + 4.0 * mixed.sum(); room = budget + nwh - cost
        if room < budget * 0.01: break
        k = np.where(can)[0]; mm = member(mp[k], mn[k], VG[a[k]]); ml = mm.argmax(1); mc = shade(mp[k], mn[k], VG[a[k]], ml); same = (L[a[k]] == L[b[k]]) & (ml == L[a[k]]); de = np.linalg.norm(lab(mc) - lab((COL[a[k]] + COL[b[k]]) / 2), axis=1); de = np.where(same, np.maximum(de - 2.0, 0), 0); dl = np.where(same, 0, np.maximum.reduce([np.linalg.norm(LP[L[a[k]]] - LP[L[b[k]]], axis=1), np.linalg.norm(LP[ml] - LP[L[a[k]]], axis=1), np.linalg.norm(LP[ml] - LP[L[b[k]]], axis=1)])); lk = ln[k]
        long = np.where(lk > (2.2 if many else 4.0), 6.0, 0); pr = np.maximum(np.maximum(de, long), np.where(lk > 0.42, dl, 0)) * lk; pr[clamp(VG[a[k]], cl)] = 0; s = np.where(pr > 0.9)[0]
        if not len(s): break
        s = s[np.argsort(-pr[s])][:max(int(room / 1.6), 1)]; sel = k[s]; mk = np.full(len(uk), -1, np.int64); mk[sel] = np.arange(len(sel)) + npos; pe = mk[iv]                       # 每条半边的中点（位置号）
        h = np.where(pe >= 0)[0]; hk = np.sort(E[h], 1); hu, hi1, hv = np.unique(hk[:, 0] * (len(VP) + 1) + hk[:, 1], return_index=True, return_inverse=True); na, nbb = E[h[hi1]].T; pos = (VP[na] + VP[nbb]) / 2; nn = VN[na] + VN[nbb]; nn /= np.linalg.norm(nn, axis=1, keepdims=True) + 1e-9; vm = member(pos, nn, VG[na]); vl = vm.argmax(1); vc = shade(pos, nn, VG[na], vl); ee = np.full(len(E), -1, np.int64); ee[h] = hv + len(VP)
        VP = np.concatenate([VP, pos]); VN = np.concatenate([VN, nn]); VG = np.concatenate([VG, VG[na]]); PI = np.concatenate([PI, pe[h[hi1]]]); ML = np.concatenate([ML, vm]); L = np.concatenate([L, vl]); COL = np.concatenate([COL, vc]); npos += len(sel); F, src = _split(F, ee.reshape(-1, 3), VP); small = small[src]
    log(f"细分 {npass} 遍：{len(F)} 面 {len(VP)} 顶点，{time.time() - t0:.1f}s")
    # —— 沿漆色交界切开
    l = L[F].copy(); m = small & ~((l[:, 0] == l[:, 1]) & (l[:, 1] == l[:, 2])); l[m] = ML[F[m]].sum(1).argmax(1)[:, None]; same = (l[:, 0] == l[:, 1]) & (l[:, 1] == l[:, 2]); T = [np.stack([F[same], l[same]], -1)]; nx = [[], [], [], [], []]; base_n = len(VP)
    def cross(a, b):
        """a、b 两端漆色不同的边上的交界点"""
        la, lb = L[a], L[b]; r = np.arange(len(a)); d0 = ML[a, la] - ML[a, lb]; d1 = ML[b, lb] - ML[b, la]; t = np.clip(d0 / np.maximum(d0 + d1, 1e-9), 0.06, 0.94)[:, None]; n = VN[a] * (1 - t) + VN[b] * t; return VP[a] * (1 - t) + VP[b] * t, n / (np.linalg.norm(n, axis=1, keepdims=True) + 1e-9), VG[a]
    allP, allN, allG = [VP], [VN], [VG]; cnt = [base_n]
    def add(p, n, g): i = np.arange(len(p)) + cnt[0]; cnt[0] += len(p); allP.append(p); allN.append(n); allG.append(g); return i
    def edge(a, b):
        s = a > b; x, y = np.where(s, b, a), np.where(s, a, b); u, i, v = np.unique(x * (base_n + 1) + y, return_index=True, return_inverse=True); return add(*cross(x[i], y[i]))[v] if len(u) else np.zeros(0, np.int64)
    m3 = (l[:, 0] != l[:, 1]) & (l[:, 1] != l[:, 2]) & (l[:, 2] != l[:, 0]); m2 = ~same & ~m3; f = F[m2]; q = l[m2]; r = np.where(q[:, 0] == q[:, 1], 0, np.where(q[:, 1] == q[:, 2], 1, 2)); ix = (np.arange(3)[None] + r[:, None]) % 3; f = np.take_along_axis(f, ix, 1); q = np.take_along_axis(q, ix, 1)
    if len(f):
        e = edge(np.concatenate([f[:, 0], f[:, 1]]), np.concatenate([f[:, 2], f[:, 2]])); p, w = e[:len(f)], e[len(f):]; A, B = q[:, 0], q[:, 2]; tri = lambda a, b, c, l: np.stack([np.stack([a, b, c], 1), np.stack([l, l, l], 1)], -1); T += [tri(f[:, 0], f[:, 1], w, A), tri(f[:, 0], w, p, A), tri(p, w, f[:, 2], B)]
    f = F[m3]; q = l[m3]
    if len(f):
        e = edge(np.concatenate([f[:, 0], f[:, 1], f[:, 2]]), np.concatenate([f[:, 1], f[:, 2], f[:, 0]])); a, b, c = e[:len(f)], e[len(f):2 * len(f)], e[2 * len(f):]; nn = VN[f].sum(1); m = add(VP[f].mean(1), nn / (np.linalg.norm(nn, axis=1, keepdims=True) + 1e-9), VG[f[:, 0]]); tri = lambda a, b, c, l: np.stack([np.stack([a, b, c], 1), np.stack([l, l, l], 1)], -1)
        T += [tri(f[:, 0], a, m, q[:, 0]), tri(f[:, 0], m, c, q[:, 0]), tri(f[:, 1], b, m, q[:, 1]), tri(f[:, 1], m, a, q[:, 1]), tri(f[:, 2], c, m, q[:, 2]), tri(f[:, 2], m, b, q[:, 2])]
    T = np.concatenate(T); VP, VN, VG = np.concatenate(allP), np.concatenate(allN), np.concatenate(allG); u, iv = np.unique(T[..., 0] * K + T[..., 1], return_inverse=True); F = iv.reshape(-1, 3); vi, vl = u // K, u % K; VP, VN, VG = VP[vi], VN[vi], VG[vi]; COL = shade(VP, VN, VG, vl); fn, fa = fnormal(VP, F); F = F[fa > 1e-7]
    log(f"切开交界：{len(F)} 面 {len(VP)} 顶点，{time.time() - t0:.1f}s")
    # —— 分块写出
    out = {}; meshes = []; idx = {}; cntg = {}
    def emit(q, v, n, c, f, extra):
        ctr = (v.min(0) + v.max(0)) / 2; sz = np.maximum(np.ptp(v, axis=0), 0.02); r = np.array([-1., 1, -1]); b = csg5((v - ctr) * r, n * r, np.round(lin2srgb(c) * 255), f); meshes.append(b); return ctr, sz, len(meshes) - 1
    order = [q for q in G if not q.get("dead")]
    for q in sorted(order, key=lambda q: q["id"] in share):
        i = q["id"]; cntg[q["g"]] = cntg.get(q["g"], 0) + 1; nm = q["name"] or f"{q['g']}_e{cntg[q['g']]}"; p = {k: v for k, v in q["p"].items()}; p["g"] = q["g"]
        if i in share:
            r, fl = share[i]
            if r not in idx: continue
            rc, sz, mi, cp = idx[r]; p.update(c=q["mid"] + (cp * (np.array([-1, 1, -1]) if fl else 1)), s=sz, mesh=mi)
            if fl: p["flip"] = True
            out[nm] = p; continue
        f = F[VG[F[:, 0]] == i]
        if not len(f): continue
        u, f = np.unique(f, return_inverse=True); f = f.reshape(-1, 3); v = VP[u]; c, sz, mi = emit(q, v, VN[u], COL[u], f, None); p.update(c=c, s=sz, mesh=mi)
        if q["clear"]: p["a"] = q.get("a") or 0.35; p["col"] = np.round(lin2srgb(np.clip(COL[u].mean(0) * MATK[kind], 0, 1)) * 255)
        idx[i] = (c, sz, mi, c - q["mid"]); out[nm] = p
    nv = sum(struct.unpack_from("<H", b, 10)[0] for b in meshes); raw = sum(map(len, meshes)); log(f"{key}：{len(out)} 块、{len(meshes)} 个网格、{nv} 顶点、{len(F)} 面、{raw / 1024:.0f} KB，{time.time() - t0:.1f}s"); return dict(kind=kind, key=key, parts=out, meshes=meshes, err=err, nv=nv, nt=int(len(F)))
def clamp(g, cl): return cl[g]

# ---------------------------------------------------------------- 存、取
def save(r, path=None):
    f = lambda v: [round(float(x), 3) for x in v] if isinstance(v, (np.ndarray, list, tuple)) else ({k: f(x) for k, x in v.items()} if isinstance(v, dict) else (float(v) if isinstance(v, np.floating) else v)); h = json.dumps(dict(kind=r["kind"], key=r["key"], err=round(float(r["err"]), 4), nv=r["nv"], nt=r["nt"], parts={k: {a: f(b) for a, b in p.items()} for k, p in r["parts"].items()}, lens=[len(b) for b in r["meshes"]]), ensure_ascii=False, separators=(",", ":")).encode()
    os.makedirs(OUT, exist_ok=True); path = path or f"{OUT}/{r['kind']}_{r['key']}.bin"; open(path, "wb").write(zlib.compress(struct.pack("<I", len(h)) + h + b"".join(r["meshes"]), 9)); return path
def load(path):
    b = zlib.decompress(open(path, "rb").read()); n = struct.unpack_from("<I", b)[0]; h = json.loads(b[4:4 + n]); p = 4 + n; m = []
    for l in h["lens"]: m.append(b[p:p + l]); p += l
    h["meshes"] = m; return h
def used(kind):
    """游戏里真用得到的模型键（ImportedMeta / ImportedAir 的 alias）"""
    return sorted({v.rstrip("~") for v in meta(kind)["alias"].values()})
if __name__ == "__main__":
    a = sys.argv[1:]
    if "--list" in a: print(" ".join(f"{d}/{k}" for d in ("veh", "air") for k in used(d))); sys.exit()
    for x in [x for x in a if not x.startswith("--")]:
        kd, k = x.split("/"); b = 14000
        if ":" in k: k, b = k.split(":"); b = int(b)
        if "--prep" in a:
            try: t = time.time(); prep(kd, k, np.random.default_rng(7), lambda s: None, t); print(f"{x} {time.time() - t:.1f}s", flush=True)
            except Exception as ex: import traceback; print(f"!! {x} {ex!r}\n" + traceback.format_exc()[-600:], flush=True)
            continue
        r = bake(kd, k, b); print(save(r))
