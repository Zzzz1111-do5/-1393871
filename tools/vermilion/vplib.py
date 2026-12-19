# 《赤桥雪谷》转换工具的共用件：调色板贴图、GLB 写出、网格焊接、Lua 数据串（两字符一个数）。
#   坐标：Blender（x 东、y 北、z 上，米）→ 游戏（X 东、Y 上、Z 南，格；1 米 = 2.8 格）。
#   GLB 里 1 格 = 0.28 个单位（Roblox 导入时 1 格 = 0.28 米），每块网格的节点放在包围盒中心。
import io, json, struct, zlib
import numpy as np

S = 2.8            # studs per metre
GU = 0.28          # GLB units per stud (Roblox imports 1 stud = 0.28 m)

def b2g(P):
    """Blender (x east, y north, z up, metres) -> game (X east, Y up, Z south, studs)."""
    P = np.asarray(P, dtype=np.float64)
    out = np.empty_like(P)
    out[..., 0] = P[..., 0] * S; out[..., 1] = P[..., 2] * S; out[..., 2] = -P[..., 1] * S
    return out

def b2g_dir(N):
    N = np.asarray(N, dtype=np.float64)
    out = np.empty_like(N)
    out[..., 0] = N[..., 0]; out[..., 1] = N[..., 2]; out[..., 2] = -N[..., 1]
    return out

# ---------------------------------------------------------------- palette
class Palette:
    """256 x 256 texture, 16 x 16 cells; every art material gets three cells (darker / base / lighter)."""
    N = 16; PX = 256
    def __init__(self, mats, shades=(0.93, 1.0, 1.07)):
        self.names = sorted(mats)
        self.shades = shades
        self.cols = {}
        for i, nm in enumerate(self.names):
            c = np.array(mats[nm]['col'], dtype=np.float64)
            for k, sh in enumerate(shades):
                self.cols[(nm, k)] = np.clip(c * sh, 0, 1)
        assert len(self.names) * len(shades) <= self.N * self.N, len(self.names)
    def cell(self, nm, k=1):
        i = self.names.index(nm) * len(self.shades) + k
        return i % self.N, i // self.N
    def uv(self, nm, k=1):
        cx, cy = self.cell(nm, k)
        return (cx + 0.5) / self.N, (cy + 0.5) / self.N      # glTF uv origin: top-left
    def uv_table(self):
        """[material index in self.names][shade] -> (u, v)"""
        t = np.zeros((len(self.names), len(self.shades), 2), dtype=np.float32)
        for i, nm in enumerate(self.names):
            for k in range(len(self.shades)): t[i, k] = self.uv(nm, k)
        return t
    def image(self):
        img = np.zeros((self.PX, self.PX, 3), dtype=np.uint8)
        img[:] = (128, 128, 128)
        c = self.PX // self.N
        for (nm, k), col in self.cols.items():
            cx, cy = self.cell(nm, k)
            img[cy * c:(cy + 1) * c, cx * c:(cx + 1) * c] = np.round(col * 255).astype(np.uint8)
        return img
    def png(self):
        return png_bytes(self.image())

def png_bytes(img):
    """Minimal PNG encoder (RGB or RGBA uint8)."""
    h, w, ch = img.shape
    raw = b''.join(b'\x00' + img[y].tobytes() for y in range(h))
    def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2 if ch == 3 else 6, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b'')

# ---------------------------------------------------------------- meshes
def weld(P, N, UV, decimals=4):
    """Triangle soup (n, 3, 3) / (n, 3, 3) / (n, 3, 2) -> indexed (verts, normals, uvs, idx)."""
    n = len(P)
    key = np.concatenate([np.round(P.reshape(-1, 3), decimals), np.round(N.reshape(-1, 3), 3), np.round(UV.reshape(-1, 2), 5)], axis=1)
    uniq, inv = np.unique(key, axis=0, return_inverse=True)
    inv = inv.reshape(-1)
    first = np.zeros(len(uniq), dtype=np.int64); first[inv] = np.arange(len(inv))
    return P.reshape(-1, 3)[first].astype(np.float32), N.reshape(-1, 3)[first].astype(np.float32), UV.reshape(-1, 2)[first].astype(np.float32), inv.reshape(n, 3).astype(np.uint32)

class Glb:
    """One GLB: many named mesh nodes sharing one palette-textured material (or per-node images)."""
    def __init__(self, generator='vermilion.py', extras=None):
        self.bin = bytearray()
        self.J = {'asset': {'version': '2.0', 'generator': generator}, 'scene': 0, 'scenes': [{'nodes': []}], 'nodes': [], 'meshes': [], 'accessors': [], 'bufferViews': [],
                  'materials': [], 'textures': [], 'images': [], 'samplers': [{'magFilter': 9728, 'minFilter': 9728, 'wrapS': 33071, 'wrapT': 33071}, {'magFilter': 9729, 'minFilter': 9987, 'wrapS': 33071, 'wrapT': 33071}]}
        if extras: self.J['asset']['extras'] = extras
        self.tris = 0
    def _view(self, data, target=None):
        while len(self.bin) % 4: self.bin.append(0)
        off = len(self.bin); self.bin += data
        bv = {'buffer': 0, 'byteOffset': off, 'byteLength': len(data)}
        if target: bv['target'] = target
        self.J['bufferViews'].append(bv)
        return len(self.J['bufferViews']) - 1
    def _acc(self, arr, ctype, typ, target=None, minmax=False, normalized=False):
        a = {'bufferView': self._view(arr.tobytes(), target), 'componentType': ctype, 'count': len(arr), 'type': typ}
        if normalized: a['normalized'] = True
        if minmax: a['min'] = [float(v) for v in arr.min(0)]; a['max'] = [float(v) for v in arr.max(0)]
        self.J['accessors'].append(a)
        return len(self.J['accessors']) - 1
    def texture(self, name, data, mime, nearest=False):
        """An embedded image + texture; returns the texture index (so several materials can share one)."""
        self.J['images'].append({'bufferView': self._view(data), 'mimeType': mime, 'name': name})
        self.J['textures'].append({'sampler': 0 if nearest else 1, 'source': len(self.J['images']) - 1})
        return len(self.J['textures']) - 1
    def material(self, name, png=None, jpg=None, nearest=True, color=None, rough=0.9, metal=0.0, double=False, normal_png=None, mr_tex=None):
        """normal_png: tangent-space normal map (OpenGL, +Y up); mr_tex: index of a shared metallic-roughness texture (see texture())."""
        m = {'name': name, 'pbrMetallicRoughness': {'metallicFactor': metal, 'roughnessFactor': rough}}
        if double: m['doubleSided'] = True
        if color is not None: m['pbrMetallicRoughness']['baseColorFactor'] = [float(c) for c in color] + [1.0]
        data = png or jpg
        if data:
            m['pbrMetallicRoughness']['baseColorTexture'] = {'index': self.texture(name, data, 'image/png' if png else 'image/jpeg', nearest)}
        if normal_png:
            m['normalTexture'] = {'index': self.texture(name + '_n', normal_png, 'image/png', False)}
        if mr_tex is not None:
            m['pbrMetallicRoughness']['metallicRoughnessTexture'] = {'index': mr_tex}
            m['pbrMetallicRoughness']['metallicFactor'] = 1.0; m['pbrMetallicRoughness']['roughnessFactor'] = 1.0
        self.J['materials'].append(m)
        return len(self.J['materials']) - 1
    def add(self, name, V, N, UV, IDX, material, center=None):
        """V in game studs (world).  The node sits at the bounding-box centre; returns (centre, size) in studs."""
        V = np.asarray(V, dtype=np.float64)
        lo, hi = V.min(0), V.max(0)
        c = (lo + hi) / 2 if center is None else np.asarray(center, dtype=np.float64)
        size = np.maximum(hi - lo, 0.05)
        loc = ((V - c) * GU).astype(np.float32)
        attr = {'POSITION': self._acc(loc, 5126, 'VEC3', 34962, minmax=True), 'NORMAL': self._acc(np.asarray(N, dtype=np.float32), 5126, 'VEC3', 34962)}
        if UV is not None: attr['TEXCOORD_0'] = self._acc(np.asarray(UV, dtype=np.float32), 5126, 'VEC2', 34962)
        IDX = np.asarray(IDX)
        if len(V) < 65536: ia = self._acc(IDX.reshape(-1).astype(np.uint16), 5123, 'SCALAR', 34963)
        else: ia = self._acc(IDX.reshape(-1).astype(np.uint32), 5125, 'SCALAR', 34963)
        self.J['meshes'].append({'name': name, 'primitives': [{'attributes': attr, 'indices': ia, 'material': material}]})
        self.J['nodes'].append({'name': name, 'mesh': len(self.J['meshes']) - 1, 'translation': [float(v) for v in c * GU]})
        self.J['scenes'][0]['nodes'].append(len(self.J['nodes']) - 1)
        self.tris += len(IDX)
        return c, size
    def save(self, path):
        if not self.J['images']: del self.J['images']; del self.J['textures']; del self.J['samplers']
        while len(self.bin) % 4: self.bin.append(0)
        self.J['buffers'] = [{'byteLength': len(self.bin)}]
        js = json.dumps(self.J, separators=(',', ':'), ensure_ascii=True).encode('utf-8')
        while len(js) % 4: js += b' '
        with open(path, 'wb') as f:
            f.write(struct.pack('<4sII', b'glTF', 2, 12 + 8 + len(js) + 8 + len(self.bin)))
            f.write(struct.pack('<I4s', len(js), b'JSON')); f.write(js)
            f.write(struct.pack('<I4s', len(self.bin), b'BIN\x00')); f.write(bytes(self.bin))
        return len(self.J['nodes']), self.tris

def face_shade(P, seed=0):
    """Per-triangle shade index 0..2 from a hash of the triangle centre (stable, position-based)."""
    c = np.floor(P.mean(1) * 1.7).astype(np.int64)
    h = (c[:, 0] * 73856093) ^ (c[:, 1] * 19349663) ^ (c[:, 2] * 83492791) ^ seed
    return (np.abs(h) % 3).astype(np.int64)

def lua_num(v, nd=2):
    s = ('%.*f' % (nd, v)).rstrip('0').rstrip('.')
    return '0' if s in ('-0', '') else s


# ---------------------------------------------------------------- Lua 数据串
# 两个字符一个数（0..8463）：ASCII 33..126 去掉双引号（34）和反斜杠（92）共 92 个字符，高位在前。
#   游戏里：DEC[byte] 查表，q = DEC[b1] * 92 + DEC[b2]（MapVermilion.lua）。
A92 = ''.join(chr(c) for c in range(33, 127) if c not in (34, 92))
assert len(A92) == 92
_A = np.frombuffer(A92.encode('ascii'), dtype=np.uint8)

def enc2(q):
    """整数数组（0..8463）→ 字符串，每个数两个字符。"""
    q = np.asarray(q, dtype=np.int64).reshape(-1)
    assert q.min() >= 0 and q.max() < 92 * 92, (q.min(), q.max())
    out = np.empty(len(q) * 2, dtype=np.uint8)
    out[0::2] = _A[q // 92]; out[1::2] = _A[q % 92]
    return out.tobytes().decode('ascii')

def enc1(q):
    q = np.asarray(q, dtype=np.int64).reshape(-1)
    assert q.min() >= 0 and q.max() < 92, (q.min(), q.max())
    return _A[q].tobytes().decode('ascii')

def enc3(q):
    q = np.asarray(q, dtype=np.int64).reshape(-1)
    assert q.min() >= 0 and q.max() < 92 ** 3
    out = np.empty(len(q) * 3, dtype=np.uint8)
    out[0::3] = _A[q // 8464]; out[1::3] = _A[(q // 92) % 92]; out[2::3] = _A[q % 92]
    return out.tobytes().decode('ascii')

def lua_rows(path, header, rows, per_line=1):
    """写一个只返回字符串数组的数据模块：return { "行", "行", … }"""
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(header.rstrip('\n') + '\nreturn {\n')
        for r in rows: f.write('"' + r + '",\n')
        f.write('}\n')
