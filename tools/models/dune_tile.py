# 沙丘地块（用户 12-01：Sketchfab 上 Rostenbach 的「Dune - Arrakis (WIP)」，CC BY 4.0——「你就把这个地形当成8x8平方公里 然后 复制套用得了」）
#   python3 -I tools/models/dune_tile.py [preview=<npz>]
#   读 models/terrain/dune_arrakis_src.glb（原模型：纯顶面，200 × 200 单位、起伏 10.5 单位），做成一块能首尾相接的 8 公里见方的沙丘：
#   ① 取成高度图（1024 × 1024），四条边修成接得上（对边差的那一截在两边各 20% 宽里摊掉、接缝两侧再抹一下）——整块可以一块接一块平铺
#   ② 降成 256 × 256 的高度表（一格 88 格，原模型的顶点间距差不多就是这么大），16 位量化，写成两个 Lua 数据模块
#      src/ReplicatedStorage/DuneTileA.lua / DuneTileB.lua（每个不到 10 万字符；采样在 DuneTile.lua：周期的 Catmull-Rom）
#   ③ 切成 11 × 11 块、每块 2048 格见方的光滑网格（Roblox 一个零件最大 2048 格），两档：细 24 × 24 格、粗 8 × 8 格，带法线、顶点色、
#      四周一圈往下的裙边（两档接缝不露缝）→ models/terrain/dune_arrakis.glb（零件叫 T_dune__H_<列>_<行> / T_dune__L_<列>_<行>，
#      另有三个小方块 T_dune__AxisO / AxisX / AxisZ：导进 Studio 以后游戏按它们认导入时的朝向、比例）
#   ④ 每块的包围盒中心高、高度 → src/ReplicatedStorage/ImportedDune.lua（客户端摆零件用）
#   水平 22528 格（11 × 2048，约 8.05 公里）；竖直按水平比例的 0.75（原比例最陡处 38°，比沙子的休止角还陡；0.75 以后 99% 的坡在 31° 以内）
import json, math, os, struct, sys
import numpy as np
from scipy.interpolate import LinearNDInterpolator, NearestNDInterpolator
from scipy.ndimage import gaussian_filter

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
SRC = os.path.join(ROOT, 'models', 'terrain', 'dune_arrakis_src.glb')
OUT_GLB = os.path.join(ROOT, 'models', 'terrain', 'dune_arrakis.glb')
RS = os.path.join(ROOT, 'src', 'ReplicatedStorage')
opt = dict(a.split('=', 1) for a in sys.argv[1:] if '=' in a)

L = 22528.0          # 一块多宽（格）
PN, PS = 11, 2048.0  # 切成几块、每块多宽
N = 256              # 高度表每边几格
HALF = 100.0         # 模型里取 ±100 单位这一块（模型 ±101.3，边上不齐）
VK = 0.75            # 竖直比例
FINE = 1024
SKIRT = 260.0        # 裙边往下多少格（细 / 粗两档接缝、和里面用零件拼的那一圈接缝：差的那一截靠它挡）
QH, QL = 24, 8       # 细 / 粗每块几格
SAND = np.array([238, 192, 112]) / 255.0

# ---------------------------------------------------------------- 读 GLB
def read_glb(path):
    b = open(path, 'rb').read()
    off = 12
    js = bn = None
    while off < len(b):
        ln, typ = struct.unpack('<II', b[off:off + 8]); off += 8
        ch = b[off:off + ln]; off += ln
        if typ == 0x4E4F534A: js = json.loads(ch.decode('utf-8'))
        elif typ == 0x004E4942: bn = ch
    CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
    NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}
    def acc(i):
        a = js['accessors'][i]; bv = js['bufferViews'][a['bufferView']]
        dt = np.dtype(CT[a['componentType']]); n = NC[a['type']]
        o = bv.get('byteOffset', 0) + a.get('byteOffset', 0); st = bv.get('byteStride', 0)
        if st and st != dt.itemsize * n:
            raw = np.frombuffer(bn, dtype=np.uint8, count=st * a['count'], offset=o).reshape(a['count'], st)[:, :dt.itemsize * n].copy()
            return raw.view(dt).reshape(a['count'], n)
        return np.frombuffer(bn, dtype=dt, count=a['count'] * n, offset=o).reshape(a['count'], n)
    def mat(n):
        if 'matrix' in n: return np.array(n['matrix'], dtype=np.float64).reshape(4, 4).T
        M = np.eye(4)
        if 'scale' in n: M = np.diag(list(n['scale']) + [1.0]) @ M
        if 'rotation' in n:
            x, y, z, w = n['rotation']
            R = np.array([[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w), 0], [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w), 0], [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y), 0], [0, 0, 0, 1]])
            M = R @ M
        if 'translation' in n:
            T = np.eye(4); T[:3, 3] = n['translation']; M = T @ M
        return M
    V = []
    def walk(ni, M):
        n = js['nodes'][ni]; M2 = M @ mat(n)
        if 'mesh' in n:
            for p in js['meshes'][n['mesh']]['primitives']:
                pos = acc(p['attributes']['POSITION']).astype(np.float64)
                V.append((M2 @ np.c_[pos, np.ones(len(pos))].T).T[:, :3])
        for c in n.get('children', []): walk(c, M2)
    for s in js['scenes'][js.get('scene', 0)]['nodes']: walk(s, np.eye(4))
    return np.concatenate(V), js.get('asset', {}).get('extras', {})

V, extras = read_glb(SRC)
print('原模型：', extras.get('title'), '|', extras.get('author'), '|', extras.get('license'))
print('顶点', len(V), '范围', V.min(0).round(2), V.max(0).round(2))

# ---------------------------------------------------------------- ① 高度图、修成接得上
cs = (np.arange(FINE) + 0.5) / FINE * 2 * HALF - HALF
gx, gz = np.meshgrid(cs, cs, indexing='ij')   # F[i, j]：i 沿 X、j 沿 Z
lin = LinearNDInterpolator(V[:, [0, 2]], V[:, 1])
F = lin(gx, gz)
bad = np.isnan(F)
if bad.any():
    F[bad] = NearestNDInterpolator(V[:, [0, 2]], V[:, 1])(gx[bad], gz[bad])
print('高度图', F.shape, '补了', int(bad.sum()), '个点；范围', F.min().round(3), F.max().round(3))

def smoothstep(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)
B = int(FINE * 0.2)
def fix_axis(F, axis):
    F = np.moveaxis(F, axis, 0).copy()
    S = (F[0] + F[-1]) * 0.5
    d0, d1 = S - F[0], S - F[-1]
    i = np.arange(FINE)
    c0 = 1 - smoothstep(i / B)
    c1 = 1 - smoothstep((FINE - 1 - i) / B)
    F += c0[:, None] * d0[None, :] + c1[:, None] * d1[None, :]
    return np.moveaxis(F, 0, axis)
before = max(np.abs(F[0] - F[-1]).max(), np.abs(F[:, 0] - F[:, -1]).max())
F = fix_axis(F, 0)
F = fix_axis(F, 1)
# 接缝两侧抹一下（绕着接）：坡度也接得上
G = gaussian_filter(F, sigma=7, mode='wrap')
i = np.arange(FINE)
ds = np.minimum(i, FINE - 1 - i) / 42.0
m1 = 1 - smoothstep(ds)
mask = np.maximum(m1[:, None], m1[None, :])
F = F * (1 - mask) + G * mask
after = max(np.abs(F[0] - F[-1]).max(), np.abs(F[:, 0] - F[:, -1]).max())
print('对边差最大：修之前 %.3f，修之后 %.4f（模型单位）' % (before, after))

# ---------------------------------------------------------------- ② 高度表
SX = L / (2 * HALF)       # 水平：一个模型单位多少格
SY = SX * VK
Fs = gaussian_filter(F, sigma=1.4, mode='wrap')
P = Fs[::FINE // N, ::FINE // N].copy()        # P[i, j]：结点在 x = i·L/N、z = j·L/N（差半个细格：不计）
P = (P - P.min()) * SY
RELIEF = float(math.ceil(P.max()))
Q = np.round(P / RELIEF * 65535).astype(np.int64)
P = Q / 65535.0 * RELIEF                        # 量化以后的（游戏里用的就是这个）
print('高度表 %d × %d，一格 %.1f 格；起伏 %.0f 格（%.0f 米），平均高 %.0f 格' % (N, N, L / N, RELIEF, RELIEF / 2.8, P.mean()))

AL = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
def enc(rows):
    out = []
    for r in rows:
        for v in r:
            v = int(v)
            out.append(AL[v >> 12] + AL[(v >> 6) & 63] + AL[v & 63])
    return ''.join(out)
half = N // 2
for name, rows in (('DuneTileA', Q[:half]), ('DuneTileB', Q[half:])):
    s = enc(rows)
    src = ('-- 沙丘地块的高度表（%s 半）：tools/models/dune_tile.py 生成，别手改。原模型：Rostenbach「Dune - Arrakis (WIP)」（Sketchfab，CC BY 4.0）\n'
           '--   %d 行 × %d 列，每个点 3 个字符（64 进制，0～65535 → 0～起伏）；先行（X）后列（Z）\n'
           'return "%s"\n') % ('前' if name.endswith('A') else '后', len(rows), N, s)
    open(os.path.join(RS, name + '.lua'), 'w', encoding='utf-8').write(src)
    print('写了', name + '.lua', len(src), '字符')

# ---------------------------------------------------------------- 采样（同 DuneTile.lua：周期的 Catmull-Rom）
def cr_w(t):
    return (((-t + 2) * t - 1) * t * 0.5, ((3 * t - 5) * t * t + 2) * 0.5, ((-3 * t + 4) * t + 1) * t * 0.5, (t - 1) * t * t * 0.5)
def sample(x, z):
    u, v = np.asarray(x, dtype=np.float64) / (L / N), np.asarray(z, dtype=np.float64) / (L / N)
    i0, j0 = np.floor(u).astype(np.int64), np.floor(v).astype(np.int64)
    wu, wv = cr_w(u - i0), cr_w(v - j0)
    h = 0.0
    for a in range(4):
        ia = (i0 + a - 1) % N
        row = 0.0
        for b in range(4):
            row = row + wv[b] * P[ia, (j0 + b - 1) % N]
        h = h + wu[a] * row
    return h
def grad(x, z, e=6.0):
    return (sample(x + e, z) - sample(x - e, z)) / (2 * e), (sample(x, z + e) - sample(x, z - e)) / (2 * e)

# 坡度统计（按采样的面）
tx = (np.arange(512) + 0.5) / 512 * L
X, Z = np.meshgrid(tx, tx, indexing='ij')
gxx, gzz = grad(X, Z)
slope = np.degrees(np.arctan(np.sqrt(gxx ** 2 + gzz ** 2)))
print('坡度：中位 %.1f°、95%% %.1f°、99%% %.1f°、最陡 %.1f°' % tuple(np.percentile(slope, [50, 95, 99, 100])))
HS = sample(X, Z)
print('采样的面：最低 %.1f、最高 %.1f（Catmull-Rom 会略微过冲）' % (HS.min(), HS.max()))

# ---------------------------------------------------------------- ③ 网格
big = gaussian_filter(P, sigma=N * 420.0 / L, mode='wrap')    # 大尺度的高（四百多格抹平）：比它高的是丘顶、低的是洼
def big_at(x, z):
    u, v = x / (L / N), z / (L / N)
    i0, j0 = np.floor(u).astype(np.int64), np.floor(v).astype(np.int64)
    fu, fv = u - i0, v - j0
    a = big[i0 % N, j0 % N] * (1 - fu) * (1 - fv) + big[(i0 + 1) % N, j0 % N] * fu * (1 - fv)
    b = big[i0 % N, (j0 + 1) % N] * (1 - fu) * fv + big[(i0 + 1) % N, (j0 + 1) % N] * fu * fv
    return a + b
def piece(pi, pk, q):
    n = q + 1
    t = np.arange(n) / q * PS
    X, Z = np.meshgrid(pi * PS + t, pk * PS + t, indexing='ij')
    H = sample(X, Z)
    gx_, gz_ = grad(X, Z)
    nrm = np.stack([-gx_, np.ones_like(gx_), -gz_], -1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    # 顶点色（相对的深浅，乘在零件颜色上）：丘顶亮一点、洼里暗一点
    k = 1 + 0.07 * np.tanh((H - big_at(X, Z)) / 70.0)
    col = np.clip(np.repeat(k[..., None], 3, -1) / 1.07, 0, 1)
    pos = np.stack([X, H, Z], -1).reshape(-1, 3)
    nor = nrm.reshape(-1, 3)
    col = col.reshape(-1, 3)
    idx = []
    for i in range(q):
        for j in range(q):
            a, b, c, d = i * n + j, (i + 1) * n + j, i * n + j + 1, (i + 1) * n + j + 1
            # 对角线挑两头高差小的那条；绕向：法线朝上（Y）
            if abs(H[i, j] - H[i + 1, j + 1]) <= abs(H[i + 1, j] - H[i, j + 1]):
                idx += [(a, d, b), (a, c, d)]
            else:
                idx += [(a, c, b), (b, c, d)]
    # 裙边：四条边各一圈往下（法线、颜色照边上的点）
    base = len(pos)
    ring = [(i, 0) for i in range(n)] + [(n - 1, j) for j in range(1, n)] + [(i, n - 1) for i in range(n - 2, -1, -1)] + [(0, j) for j in range(n - 2, 0, -1)]
    sp, sn, sc = [], [], []
    for (i, j) in ring:
        p = pos[i * n + j].copy(); p[1] -= SKIRT
        sp.append(p); sn.append(nor[i * n + j]); sc.append(col[i * n + j])
    m = len(ring)
    for r in range(m):
        i0_, j0_ = ring[r]; i1_, j1_ = ring[(r + 1) % m]
        a, b = i0_ * n + j0_, i1_ * n + j1_
        c, d = base + r, base + (r + 1) % m
        idx += [(a, b, c), (b, d, c)]
    pos = np.concatenate([pos, np.array(sp)]); nor = np.concatenate([nor, np.array(sn)]); col = np.concatenate([col, np.array(sc)])
    return pos, nor, col, np.array(idx, dtype=np.int64), float(H.min()), float(H.max())

def check_winding(pos, idx):
    a, b, c = pos[idx[:, 0]], pos[idx[:, 1]], pos[idx[:, 2]]
    return np.cross(b - a, c - a)[:, 1]

class Glb:
    def __init__(self):
        self.bin = bytearray(); self.views = []; self.accs = []; self.meshes = []; self.nodes = []
    def view(self, data, target):
        while len(self.bin) % 4: self.bin.append(0)
        self.views.append({'buffer': 0, 'byteOffset': len(self.bin), 'byteLength': len(data), 'target': target})
        self.bin += data
        return len(self.views) - 1
    def acc(self, arr, ctype, typ, target, minmax=False, normalized=False):
        a = {'bufferView': self.view(arr.tobytes(), target), 'componentType': ctype, 'count': len(arr), 'type': typ}
        if normalized: a['normalized'] = True
        if minmax:
            a['min'] = [float(v) for v in arr.min(0)]; a['max'] = [float(v) for v in arr.max(0)]
        self.accs.append(a)
        return len(self.accs) - 1
    def mesh(self, name, pos, nor, col, idx, at):
        attr = {'POSITION': self.acc(pos.astype(np.float32), 5126, 'VEC3', 34962, True),
                'NORMAL': self.acc(nor.astype(np.float32), 5126, 'VEC3', 34962)}
        if col is not None:
            c8 = np.concatenate([np.round(np.clip(col, 0, 1) * 255), np.full((len(col), 1), 255)], 1).astype(np.uint8)
            attr['COLOR_0'] = self.acc(c8, 5121, 'VEC4', 34962, normalized=True)
        prim = {'attributes': attr, 'indices': self.acc(idx.astype(np.uint16).reshape(-1), 5123, 'SCALAR', 34963), 'material': 0, 'mode': 4}
        self.meshes.append({'name': name, 'primitives': [prim]})
        self.nodes.append({'name': name, 'mesh': len(self.meshes) - 1, 'translation': [float(v) for v in at]})
    def save(self, path, extras):
        js = {'asset': {'version': '2.0', 'generator': 'dune_tile.py', 'extras': extras}, 'scene': 0,
              'scenes': [{'nodes': list(range(len(self.nodes)))}], 'nodes': self.nodes, 'meshes': self.meshes,
              'materials': [{'name': 'DuneSand', 'pbrMetallicRoughness': {'baseColorFactor': [float(SAND[0]), float(SAND[1]), float(SAND[2]), 1.0], 'metallicFactor': 0.0, 'roughnessFactor': 1.0}}],
              'accessors': self.accs, 'bufferViews': self.views, 'buffers': [{'byteLength': len(self.bin)}]}
        jb = json.dumps(js, separators=(',', ':')).encode('utf-8')
        while len(jb) % 4: jb += b' '
        while len(self.bin) % 4: self.bin.append(0)
        total = 12 + 8 + len(jb) + 8 + len(self.bin)
        with open(path, 'wb') as f:
            f.write(struct.pack('<III', 0x46546C67, 2, total))
            f.write(struct.pack('<II', len(jb), 0x4E4F534A)); f.write(jb)
            f.write(struct.pack('<II', len(self.bin), 0x004E4942)); f.write(bytes(self.bin))

MS = 0.28   # GLB 里的单位：米（Roblox 导入按 1 格 0.28 米；导进来多大都没关系，游戏里按 ImportedDune 的尺寸重新摆）
glb = Glb()
meta = {'H': {}, 'L': {}}
prev = {'v': [], 'f': [], 'c': []}
vbase = 0
tris = {'H': 0, 'L': 0}
for lod, q in (('H', QH), ('L', QL)):
    for pi in range(PN):
        for pk in range(PN):
            pos, nor, col, idx, h0, h1 = piece(pi, pk, q)
            wy = check_winding(pos, idx[: q * q * 2])
            assert (wy > 0).all(), '顶面三角形绕向不对'
            y0, y1 = h0 - SKIRT, h1
            cx, cy, cz = (pi + 0.5) * PS, (y0 + y1) * 0.5, (pk + 0.5) * PS
            loc = pos - np.array([cx, cy, cz])
            glb.mesh('T_dune__%s_%d_%d' % (lod, pi, pk), loc * MS, nor, col, idx, (cx * MS, cy * MS, cz * MS))
            meta[lod][(pi, pk)] = (cy, y1 - y0)
            tris[lod] += len(idx)
            if lod == 'H' and 'preview' in opt:
                prev['v'].append(pos); prev['f'].append(idx + vbase); prev['c'].append(col * SAND * 1.07); vbase += len(pos)
# 三个记朝向的小方块（原点、+X 1000 格、+Z 1000 格处，都在地块底下 400 格）
def cube(s):
    v = np.array([[-1, -1, -1], [1, -1, -1], [1, 1, -1], [-1, 1, -1], [-1, -1, 1], [1, -1, 1], [1, 1, 1], [-1, 1, 1]], dtype=np.float64) * s
    f = np.array([[0, 2, 1], [0, 3, 2], [4, 5, 6], [4, 6, 7], [0, 1, 5], [0, 5, 4], [2, 3, 7], [2, 7, 6], [1, 2, 6], [1, 6, 5], [0, 4, 7], [0, 7, 3]])
    n = v / np.linalg.norm(v, axis=1, keepdims=True)
    return v, n, f
cv, cn, cf = cube(8.0)
for name, at in (('AxisO', (0, -400, 0)), ('AxisX', (1000, -400, 0)), ('AxisZ', (0, -400, 1000)), ('AxisY', (0, 600, 0))):
    glb.mesh('T_dune__' + name, cv * MS, cn, None, cf, (at[0] * MS, at[1] * MS, at[2] * MS))
glb.save(OUT_GLB, {'title': 'Dune tile (11 x 11 pieces, two LODs) derived from "Dune - Arrakis (WIP)"',
                   'author': 'Rostenbach (https://sketchfab.com/Rostenbach)', 'license': 'CC-BY-4.0 (http://creativecommons.org/licenses/by/4.0/)',
                   'source': 'https://sketchfab.com/3d-models/dune-arrakis-wip-58bd8be249944f1b892a52eb52e06024',
                   'changes': 'resampled to a seamless periodic heightfield, vertical scale 0.75, cut into 2048-stud pieces'})
print('写了', os.path.relpath(OUT_GLB, ROOT), '%.1f MB：%d 个网格（细 %d 片三角形、粗 %d 片）' % (os.path.getsize(OUT_GLB) / 1e6, len(glb.meshes), tris['H'], tris['L']))

# ---------------------------------------------------------------- ④ ImportedDune.lua
lines = ['-- 沙丘地块切出来的网格（models/terrain/dune_arrakis.glb）每块的包围盒：tools/models/dune_tile.py 生成，别手改',
         '--   HI 细（%d × %d 格一块，零件名 T_dune__H_列_行）、LO 粗（%d × %d，T_dune__L_列_行）；每块 { 包围盒中心高（地块最低处算 0）, 包围盒多高 }，键 = 列 * %d + 行（列沿 X、行沿 Z，从 0 起）' % (QH, QH, QL, QL, PN),
         'return {',
         '  L = %d, PN = %d, PS = %d, RELIEF = %d, SKIRT = %d, QH = %d, QL = %d,' % (L, PN, PS, RELIEF, SKIRT, QH, QL),
         '  AXIS = { O = { 0, -400, 0 }, X = { 1000, -400, 0 }, Z = { 0, -400, 1000 }, Y = { 0, 600, 0 } },']
for lod in ('H', 'L'):
    lines.append('  %s = {' % {'H': 'HI', 'L': 'LO'}[lod])
    row = []
    for pi in range(PN):
        for pk in range(PN):
            cy, sy = meta[lod][(pi, pk)]
            row.append('[%d] = { %.2f, %.2f }' % (pi * PN + pk, cy, sy))
        lines.append('    ' + ', '.join(row) + ',')
        row = []
    lines.append('  },')
lines.append('}')
open(os.path.join(RS, 'ImportedDune.lua'), 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
print('写了 ImportedDune.lua')
json.dump({'L': L, 'N': N, 'RELIEF': RELIEF, 'mean': float(P.mean()), 'PN': PN, 'PS': PS}, open(os.path.join(ROOT, 'models', 'terrain', 'dune_arrakis.json'), 'w'))
if 'preview' in opt:
    np.savez(opt['preview'], v=np.concatenate(prev['v']), f=np.concatenate(prev['f']), c=np.clip(np.concatenate(prev['c']), 0, 1), P=P)
    print('预览', opt['preview'])
