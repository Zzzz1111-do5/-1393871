# 读 Roblox 的二进制地点文件（.rbxl）：只解析数据，不执行里面的任何脚本。tools/vermilion/codex_place.py 用它读 codex 的工程。
#   R = load(path, lz4mod=lz4.block, zstdmod=zstandard)
#     R.classes[类名] = { refs（各实例的号）, props{属性名: (类型号, 值)}, service }；R.parent[ref] = 父级的号
#     值：字符串是 bytes 的列表；数是 numpy 数组；CFrame 是 { rot_id, rot（n×9，编号 0 的才有）, pos（n×3）}
import sys, struct, collections
import numpy as np

def _deint(buf, n, w):
    """n 个 w 字节的数，按字节交错存的（大端）→ uint 数组"""
    a = np.frombuffer(buf, dtype=np.uint8, count=n * w).reshape(w, n)
    out = np.zeros(n, dtype=np.uint64)
    for k in range(w): out = (out << np.uint64(8)) | a[k].astype(np.uint64)
    return out
def _zz(u): return (u >> np.uint64(1)).astype(np.int64) ^ -(u & np.uint64(1)).astype(np.int64)
def _rf(u):
    """Roblox 的浮点：符号位挪到最低位"""
    u = u.astype(np.uint32)
    return ((u >> np.uint32(1)) | (u << np.uint32(31))).view(np.float32)

class Rbxl: pass

def load(path, want_strings=True, lz4mod=None, zstdmod=None):
    d = open(path, 'rb').read()
    assert d[:14] == b'<roblox!\x89\xff\r\n\x1a\n'
    R = Rbxl(); R.classes = {}; R.byid = {}; R.meta = {}; R.sstr = []
    p = 32
    def rstr(b, q):
        n = struct.unpack_from('<I', b, q)[0]
        return b[q + 4:q + 4 + n], q + 4 + n
    while p < len(d):
        name = d[p:p + 4]; clen, ulen, _ = struct.unpack_from('<III', d, p + 4); p += 16
        raw = d[p:p + (clen or ulen)]; p += (clen or ulen)
        if clen == 0: b = raw
        elif raw[:4] == b'\x28\xb5\x2f\xfd': b = zstdmod.ZstdDecompressor().decompress(raw, max_output_size=ulen)
        else: b = lz4mod.decompress(raw, uncompressed_size=ulen)
        assert len(b) == ulen, (name, len(b), ulen)
        if name == b'META':
            n = struct.unpack_from('<I', b, 0)[0]; q = 4
            for _ in range(n):
                k, q = rstr(b, q); v, q = rstr(b, q); R.meta[k.decode()] = v.decode()
        elif name == b'SSTR':
            ver, n = struct.unpack_from('<II', b, 0); q = 8
            for _ in range(n):
                q += 16; s, q = rstr(b, q); R.sstr.append(s)
        elif name == b'INST':
            cid = struct.unpack_from('<I', b, 0)[0]; cn, q = rstr(b, 4)
            fmt = b[q]; n = struct.unpack_from('<I', b, q + 1)[0]; q += 5
            refs = np.cumsum(_zz(_deint(b[q:], n, 4)))
            c = dict(name=cn.decode(), refs=refs, props={}, service=bool(fmt))
            R.classes[c['name']] = c; R.byid[cid] = c
        elif name == b'PROP':
            cid = struct.unpack_from('<I', b, 0)[0]; pn, q = rstr(b, 4)
            t = b[q]; q += 1; c = R.byid[cid]; n = len(c['refs']); body = b[q:]
            v = None
            if t in (0x01, 0x1D):       # 字符串 / 字节码
                if want_strings:
                    v = []; r = 0
                    for _ in range(n):
                        s, r = rstr(body, r); v.append(s)
                else: v = ('strings', len(body))
            elif t == 0x02: v = np.frombuffer(body, dtype=np.uint8, count=n).astype(bool)
            elif t == 0x03: v = _zz(_deint(body, n, 4))
            elif t == 0x04: v = _rf(_deint(body, n, 4))
            elif t == 0x05: v = np.frombuffer(body, dtype='<f8', count=n)
            elif t in (0x0B, 0x12): v = _deint(body, n, 4).astype(np.int64)
            elif t == 0x0C or t == 0x0E:
                v = np.stack([_rf(_deint(body[k * 4 * n:], n, 4)) for k in range(3)], axis=1)
            elif t == 0x0D:
                v = np.stack([_rf(_deint(body[k * 4 * n:], n, 4)) for k in range(2)], axis=1)
            elif t == 0x10 or t == 0x1E:      # CFrame /（可选的 CFrame：前面多一个类型字节）
                r = 0
                if t == 0x1E: r = 1
                rot = np.zeros((n, 9), dtype=np.float32); ids = np.zeros(n, dtype=np.int32)
                for i in range(n):
                    k = body[r]; r += 1; ids[i] = k
                    if k == 0:
                        rot[i] = np.frombuffer(body, dtype='<f4', count=9, offset=r); r += 36
                pos = np.stack([_rf(_deint(body[r + k * 4 * n:], n, 4)) for k in range(3)], axis=1)
                v = dict(rot_id=ids, rot=rot, pos=pos)
            elif t == 0x13: v = np.cumsum(_zz(_deint(body, n, 4)))
            elif t == 0x1A: v = np.frombuffer(body, dtype=np.uint8, count=3 * n).reshape(3, n).T
            elif t == 0x1B or t == 0x21: v = _zz(_deint(body, n, 8))
            elif t == 0x1C: v = _deint(body, n, 4).astype(np.int64)
            else: v = ('raw', t, len(body))
            c['props'][pn.decode()] = (t, v)
        elif name == b'PRNT':
            n = struct.unpack_from('<I', b, 1)[0]
            ch = np.cumsum(_zz(_deint(b[5:], n, 4))); pa = np.cumsum(_zz(_deint(b[5 + 4 * n:], n, 4)))
            R.parent = dict(zip(ch.tolist(), pa.tolist())); R.prnt = (ch, pa)
        elif name == b'END\x00': break
    return R
