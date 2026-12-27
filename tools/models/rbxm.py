"""读 Roblox 的二进制模型 / 地点文件（.rbxm / .rbxl）：read(字节) → [实例 dict(cls, ref, parent, p={属性})]。只认上传后读回要用的几种属性类型，别的跳过。
  python tools/models/rbxm.py 文件.rbxm [类名]   列出这一类的属性（核对属性叫什么名字）"""
import struct, sys
import numpy as np
def _unpack(b):
    if b[:4] == b"\x28\xb5\x2f\xfd": import zstandard; return lambda n: zstandard.ZstdDecompressor().decompress(b, max_output_size=n)
    import lz4.block; return lambda n: lz4.block.decompress(b, uncompressed_size=n)
class R:
    def __init__(s, b): s.b, s.i = b, 0
    def u8(s): s.i += 1; return s.b[s.i - 1]
    def u32(s): s.i += 4; return struct.unpack_from("<I", s.b, s.i - 4)[0]
    def raw(s, n): s.i += n; return s.b[s.i - n:s.i]
    def text(s): return s.raw(s.u32())
    def inter(s, n, w=4): return np.frombuffer(s.raw(n * w), np.uint8).reshape(w, n).T.copy().view(">u4" if w == 4 else ">u8").reshape(n)
    def ints(s, n, w=4): v = s.inter(n, w).astype(np.uint64); return (v >> np.uint64(1)).astype(np.int64) ^ -(v & np.uint64(1)).astype(np.int64)
    def refs(s, n): return np.cumsum(s.ints(n))
    def floats(s, n): v = s.inter(n).astype(np.uint32); return ((v >> 1) | (v << 31)).astype(np.uint32).view(np.float32)
_ROT = {}
def _rot():
    """编号的 24 种正交转角"""
    if not _ROT:
        N = np.array([[1, 0, 0], [0, 1, 0], [0, 0, 1], [-1, 0, 0], [0, -1, 0], [0, 0, -1]], float)
        for r in range(6):
            for u in range(6):
                if abs(N[r] @ N[u]) < 0.5: _ROT[r * 6 + u + 1] = np.stack([N[r], N[u], np.cross(N[r], N[u])], 1).reshape(-1)
    return _ROT
def _values(r, t, n):
    if t == 0x01: return [r.text() for _ in range(n)]
    if t == 0x02: return [bool(x) for x in r.raw(n)]
    if t == 0x03: return r.ints(n).tolist()
    if t == 0x04: return r.floats(n).tolist()
    if t == 0x05: return np.frombuffer(r.raw(8 * n), "<f8").tolist()
    if t in (0x0C, 0x0E): return np.stack([r.floats(n) for _ in range(3)], 1).tolist()
    if t == 0x0D: return np.stack([r.floats(n) for _ in range(2)], 1).tolist()
    if t == 0x10:
        M = [np.frombuffer(r.raw(36), "<f4").tolist() if (q := r.u8()) == 0 else _rot()[q].tolist() for _ in range(n)]; P = np.stack([r.floats(n) for _ in range(3)], 1).tolist(); return [p + m for p, m in zip(P, M)]      # x y z + 九个转角数
    if t in (0x12, 0x0B): return r.inter(n).tolist()
    if t == 0x13: return r.refs(n).tolist()
    if t == 0x1A: return np.stack([np.frombuffer(r.raw(n), np.uint8) for _ in range(3)], 1).tolist()
    if t == 0x1B: return r.ints(n, 8).tolist()
    if t == 0x22:      # Content：来源种类、网址
        k = r.ints(n).tolist(); u = [r.text() for _ in range(r.u32())]; j = iter(u); return [next(j) if x == 1 else b"" for x in k]
    return None
def read(b, want=None):
    assert b[:8] == b"<roblox!", b[:40]; i = 32; C = {}; I = {}; skip = {}
    while i < len(b):
        nm = b[i:i + 4]; c, u = struct.unpack_from("<II", b, i + 4); d = b[i + 16:i + 16 + (c or u)]; i += 16 + (c or u)
        if nm == b"END\0": break
        if nm not in (b"INST", b"PROP", b"PRNT"): continue
        r = R(_unpack(d)(u) if c else d)
        if nm == b"INST":
            q = r.u32(); cls = r.text().decode(); r.u8(); f = r.refs(r.u32()).tolist(); C[q] = (cls, f)
            for x in f: I[x] = dict(cls=cls, ref=x, parent=None, p={})
        elif nm == b"PROP":
            q = r.u32(); cls, f = C[q]
            if want and cls not in want: continue
            n = r.text().decode(); t = r.u8(); v = _values(r, t, len(f))
            if v is None: skip.setdefault((cls, n), t); [I[x]["p"].__setitem__(n, f"<类型 {t:#x}>") for x in f]
            else: [I[x]["p"].__setitem__(n, y) for x, y in zip(f, v)]
        else:
            r.u8(); n = r.u32(); a, p = r.refs(n).tolist(), r.refs(n).tolist()
            for x, y in zip(a, p): I[x]["parent"] = I.get(y)
    return list(I.values())
if __name__ == "__main__":
    L = read(open(sys.argv[1], "rb").read()); w = sys.argv[2] if len(sys.argv) > 2 else None; n = {}
    for x in L: n[x["cls"]] = n.get(x["cls"], 0) + 1
    print(n)
    for x in L:
        if x["cls"] == w: print({k: (v if not isinstance(v, bytes) or len(v) < 90 else f"{len(v)} 字节") for k, v in sorted(x["p"].items())}); break
