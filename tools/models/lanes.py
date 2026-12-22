#!/usr/bin/env python3
# 沙海的车道（用户 12-18「目前这个游戏这个坦克爬坡时间太久了，你干脆设计几个小道，让两边尽快可以交战」）
#   三条路从两边出生点的前沿出来，各自穿过据点通到对面：西路（A、B）、中路（C）、东路（D、E）。
#   · 走法：32 格的网格上做 Dijkstra，边的代价 = 长度 × (1 + K × 坡²)——K 小走得直（要多挖）、K 大顺着沙丘间的沟走（绕远）；
#     每一段（两个路点之间）的 K 是比过的（开车时间 + 深挖的罚分最少，见 SEGS）
#   · 线形：先 Douglas–Peucker 去掉网格的锯齿，再 Chaikin 磨圆四遍，每 16 格取一个点
#   · 纵断面：原地面高顺着路高斯平滑（σ 160 格），出生点前沿、据点钉在原地面高（据点前后各一百来格是平的）；
#     坡度限在 12%（约 7°：二战的车也能 20 格 / 秒上坡）；挖深超过 100 格、填高超过 60 格的地方贴着地面走（那里最陡 20%）
#   · 路宽 40 格（半宽 W 20），路面是夯实的土（Ground：开起来比沙地快三成，Client/Drive.lua SURF）；
#     路两边的坡在游戏里按 HoggarTerrain.lua 的公式现算（挖方的坡、填方的坡都是 SB 的斜率，碰到原地面为止）
#   写 src/ReplicatedStorage/HoggarLanes.lua（每条路一串 x、z、路面高）；--png 目录：路线图、纵断面图
#   用法（仓库根目录）：python3 -I tools/models/lanes.py [--png 目录]
import os, re, sys, json, math
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import dijkstra

ROOT = os.getcwd()
RS = os.path.join(ROOT, 'src', 'ReplicatedStorage')
OUT = os.path.join(RS, 'HoggarLanes.lua')
PNG = sys.argv[sys.argv.index('--png') + 1] if '--png' in sys.argv else None

# ---------------------------------------------------------------- 地形：同 DuneTile.lua（周期 Catmull-Rom）
AL = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
VAL = {c: i for i, c in enumerate(AL)}
meta = open(os.path.join(RS, 'ImportedDune.lua'), encoding='utf-8').read()
L = int(re.search(r'L = (\d+)', meta).group(1)); PS = int(re.search(r'PS = (\d+)', meta).group(1))
RELIEF = float(re.search(r'RELIEF = ([\d.]+)', meta).group(1))
dsrc = open(os.path.join(RS, 'DuneTile.lua'), encoding='utf-8').read()
OPX, OPZ = (int(v) for v in re.search(r'local OPX, OPZ = (\d+), (\d+)', dsrc).groups())
N = 256
CELL = L / N
OX, OZ = OPX * PS, OPZ * PS
BASE = int(re.search(r'local BASE = (\d+)', open(os.path.join(RS, 'HoggarTerrain.lua'), encoding='utf-8').read()).group(1))
vals = []
for name in ('DuneTileA', 'DuneTileB'):
    t = re.search(r'return "([^"]+)"', open(os.path.join(RS, name + '.lua'), encoding='utf-8').read()).group(1)
    for p in range(0, len(t), 3):
        vals.append((VAL[t[p]] * 4096 + VAL[t[p + 1]] * 64 + VAL[t[p + 2]]) / 65535 * RELIEF)
assert len(vals) == N * N
H = np.array(vals).reshape(N, N)


def _w(t):
    t2 = t * t
    return (((-t + 2) * t - 1) * t * 0.5, ((3 * t - 5) * t2 + 2) * 0.5, ((-3 * t + 4) * t + 1) * t * 0.5, (t - 1) * t2 * 0.5)


def height(x, z):
    u = (np.asarray(x, float) + OX) / CELL
    v = (np.asarray(z, float) + OZ) / CELL
    i0, j0 = np.floor(u).astype(int), np.floor(v).astype(int)
    a, b = _w(u - i0), _w(v - j0)
    out = np.zeros_like(u)
    for di in range(4):
        ii = (i0 - 1 + di) % N
        for dj in range(4):
            out = out + a[di] * b[dj] * H[ii, (j0 - 1 + dj) % N]
    return BASE + out


# ---------------------------------------------------------------- 出生点、据点（同 MapHoggar.lua）
mh = open(os.path.join(RS, 'MapHoggar.lua'), encoding='utf-8').read()
BASES = {}
for side in ('atk', 'def'):
    m = re.search(side + r' = \{ x = (-?\d+), z = (-?\d+), yaw = ([^ ]+) \}', mh)
    BASES[side] = (float(m.group(1)), float(m.group(2)), math.pi if 'pi' in m.group(3) else float(m.group(3)))
PTS = {}
for m in re.finditer(r'local P_(\w) = \{ id = "\w", x = (-?\d+), z = (-?\d+)', mh):
    PTS[m.group(1)] = (float(m.group(2)), float(m.group(3)))


def baseW(side, lx, lz):
    x, z, yaw = BASES[side]
    c, s = math.cos(yaw), math.sin(yaw)
    return x + lx * c + lz * s, z - lx * s + lz * c


# 出生点前沿的三个口（营地 ±360 格见方：前沿外 30 格）——攻方车头朝北（−Z）、守方朝南；西路的口在西边
EXIT_X, EXIT_Z = 250, -390
WP = dict(PTS)
WP['atkW'], WP['atkC'], WP['atkE'] = baseW('atk', -EXIT_X, EXIT_Z), baseW('atk', 0, EXIT_Z), baseW('atk', EXIT_X, EXIT_Z)
WP['defW'], WP['defC'], WP['defE'] = baseW('def', EXIT_X, EXIT_Z), baseW('def', 0, EXIT_Z), baseW('def', -EXIT_X, EXIT_Z)
# 三条路：路点、每段的 K（比过的：见文件头）
ROADS = [
    ('west', [('atkW', 'A', 4), ('A', 'B', 4), ('B', 'defW', 16)]),
    ('center', [('atkC', 'C', 8), ('C', 'defC', 4)]),
    ('east', [('atkE', 'D', 4), ('D', 'E', 64), ('E', 'defE', 4)]),
]
W, SB = 20, 0.9          # 路半宽、两边坡的斜率（HoggarTerrain.lua 照这个现算）
G, G2 = 0.12, 0.20       # 纵坡上限：平时 / 贴地走的那几处
CUT, FILL = 100, 60      # 挖深、填高超过这么多就贴着地面走
DS, SIG = 16, 160

# ---------------------------------------------------------------- 找路
R0, S = 11200, 32
xs = np.arange(-R0, R0 + 1, S)
n = len(xs)
X, Z = np.meshgrid(xs, xs, indexing='ij')
HH = height(X, Z)
idx = np.arange(n * n).reshape(n, n)
_graphs = {}


def graph(K):
    if K in _graphs:
        return _graphs[K]
    rows, cols, w = [], [], []
    for di, dj in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)]:
        ia = slice(max(0, -di), n - max(0, di)); ja = slice(max(0, -dj), n - max(0, dj))
        ib = slice(max(0, di), n - max(0, -di)); jb = slice(max(0, dj), n - max(0, -dj))
        d = S * (2 ** 0.5 if di and dj else 1)
        s = (HH[ib, jb] - HH[ia, ja]) / d
        rows.append(idx[ia, ja].ravel()); cols.append(idx[ib, jb].ravel()); w.append((d * (1 + K * s * s)).ravel())
    g = coo_matrix((np.concatenate(w), (np.concatenate(rows), np.concatenate(cols))), shape=(n * n, n * n)).tocsr()
    _graphs[K] = g
    return g


def node(x, z): return int(round((x + R0) / S)) * n + int(round((z + R0) / S))


def route(a, b, K):
    s0, s1 = node(*WP[a]), node(*WP[b])
    _, pred = dijkstra(graph(K), directed=True, indices=[s0], return_predecessors=True)
    c, out = s1, [s1]
    while c != s0:
        c = pred[0, c]
        out.append(c)
    pts = [(float(xs[c // n]), float(xs[c % n])) for c in out[::-1]]
    pts[0], pts[-1] = WP[a], WP[b]   # 两头落在路点上（不是网格点）
    return pts


def dp(pts, tol):
    pts = np.asarray(pts, float)
    if len(pts) < 3:
        return pts
    a, b = pts[0], pts[-1]
    ab = b - a
    LL = np.hypot(*ab)
    d = np.hypot(*(pts - a).T) if LL < 1e-9 else np.abs(ab[0] * (pts[:, 1] - a[1]) - ab[1] * (pts[:, 0] - a[0])) / LL
    i = int(np.argmax(d))
    if d[i] <= tol:
        return np.array([a, b])
    return np.vstack([dp(pts[:i + 1], tol)[:-1], dp(pts[i:], tol)])


def chaikin(p, it=4):
    for _ in range(it):
        q = [p[0]]
        for i in range(len(p) - 1):
            q.append(0.75 * p[i] + 0.25 * p[i + 1])
            q.append(0.25 * p[i] + 0.75 * p[i + 1])
        q.append(p[-1])
        p = np.array(q)
    return p


def resample(p, ds):
    seg = np.hypot(*(np.diff(p, axis=0).T))
    s = np.concatenate([[0], np.cumsum(seg)])
    m = max(2, int(round(s[-1] / ds)) + 1)
    ss = np.linspace(0, s[-1], m)
    return np.stack([np.interp(ss, s, p[:, 0]), np.interp(ss, s, p[:, 1])], 1), ss


def grade(pr, pins, g, ds, it=60):
    ps = set(pins)
    for _ in range(it):
        for i in range(1, len(pr)):
            if i not in ps:
                pr[i] = min(max(pr[i], pr[i - 1] - g * ds), pr[i - 1] + g * ds)
        for i in range(len(pr) - 2, -1, -1):
            if i not in ps:
                pr[i] = min(max(pr[i], pr[i + 1] - g * ds), pr[i + 1] + g * ds)
    return pr


def build(name, segs):
    raw = []
    for a, b, K in segs:
        r = route(a, b, K)
        raw += r if not raw else r[1:]
    wps = [segs[0][0]] + [b for _, b, _ in segs]
    q, s = resample(chaikin(dp(raw, 48), 4), DS)
    h = height(q[:, 0], q[:, 1])
    k = int(SIG / DS * 3)
    xk = np.arange(-k, k + 1)
    ker = np.exp(-0.5 * (xk * DS / SIG) ** 2)
    ker /= ker.sum()
    t = np.convolve(np.pad(h, k, mode='edge'), ker, mode='valid')
    pins = [int(np.argmin(np.hypot(q[:, 0] - WP[w][0], q[:, 1] - WP[w][1]))) for w in wps]
    for i in pins:
        for j in range(max(0, i - 6), min(len(t), i + 7)):
            t[j] = h[i]
    pr = t.copy()
    for i in pins:
        pr[i] = h[i]
    ds = float(s[1] - s[0])   # 实际的点距（总长按整数个点均分，比 16 格差一点点）
    pr = grade(pr, pins, G, ds)
    for _ in range(6):   # 挖太深、填太高的地方贴着地面（那里坡陡一点，最多 G2）
        pr = np.minimum(np.maximum(pr, h - CUT), h + FILL)
        pr = grade(pr, pins, G2, ds, 20)
    return {'name': name, 'q': q, 's': s, 'h': h, 'p': pr, 'pins': pins, 'wps': wps}


roads = [build(nm, sg) for nm, sg in ROADS]

# ---------------------------------------------------------------- 写 Lua
L_ = ['--!optimize 2',
      '-- 自动生成（python3 -I tools/models/lanes.py），别手改：沙海的三条车道（用户 12-18「坦克爬坡时间太久了，你干脆设计几个小道，让两边尽快可以交战」）',
      '--   西路（攻方前沿 → A → B → 守方前沿）、中路（→ C →）、东路（→ D → E →）。每条路每 16 格一个点：x, z, 路面高（格）。',
      '--   HoggarTerrain.lua 照它改地面高：路上是路面高；两边按 SB 的斜率挖 / 填到碰上原地面；路面材质 Ground（夯土，开起来比沙地快）',
      'return {',
      '  W = %d, SB = %s,   -- 路半宽、两边坡的斜率' % (W, SB),
      '  roads = {']
for r in roads:
    flat = []
    for (x, z), y in zip(r['q'], r['p']):
        flat += ['%.1f' % x, '%.1f' % z, '%.1f' % y]
    L_.append('    { name = "%s", via = "%s", d = { %s } },' % (r['name'], '-'.join(r['wps']), ', '.join(flat)))
L_ += ['  },', '}', '']
open(OUT, 'w', encoding='utf-8').write('\n'.join(L_))


# ---------------------------------------------------------------- 报告：长度、坡、挖填、开到据点要多久
def vel(s, ks, ka):
    up = np.maximum(s, 0)
    return np.minimum(31.0 * ks, 22.6 * 3.0 * ka / (18 * up + 1.37))


for r in roads:
    s, p, h = r['s'], r['p'], r['h']
    gr = np.abs(np.diff(p)) / np.diff(s)
    c = p - h
    sl = np.diff(p) / np.diff(s)
    Lseg = np.diff(s) * np.sqrt(1 + sl * sl)
    tf = np.concatenate([[0], np.cumsum(Lseg / vel(sl, 1.06, 1.05))])
    tb = np.concatenate([[0], np.cumsum((Lseg / vel(-sl, 1.06, 1.05))[::-1])])[::-1]
    times = '，'.join('%s %d 秒 / %d 秒' % (w, tf[i], tb[i]) for w, i in zip(r['wps'], r['pins']))
    print('%-6s 长 %5.0f 格  坡最陡 %.0f%%（超过 12%% 的占 %.1f%%）  挖最深 %3.0f  填最高 %3.0f  从攻方 / 守方开过来：%s' % (
        r['name'], s[-1], gr.max() * 100, 100 * (gr > G + 1e-4).mean(), -c.min(), c.max(), times))
print('写好了', OUT)

if PNG:
    from PIL import Image, ImageDraw
    os.makedirs(PNG, exist_ok=True)
    SS = 32
    gx = np.gradient(HH, SS, axis=0)
    gz = np.gradient(HH, SS, axis=1)
    lt = np.array([-0.6, 0.7, -0.4])
    lt /= np.linalg.norm(lt)
    nn = np.sqrt(gx ** 2 + 1 + gz ** 2)
    shade = np.clip((-gx * lt[0] + lt[1] - gz * lt[2]) / nn, 0, 1)
    hn = (HH - HH.min()) / (HH.max() - HH.min())
    img = np.stack([(90 + 150 * hn), (70 + 120 * hn), (40 + 60 * hn)], -1) * (0.45 + 0.55 * shade)[..., None]
    im = Image.fromarray(np.transpose(img.clip(0, 255).astype(np.uint8), (1, 0, 2)))
    d = ImageDraw.Draw(im)
    def px(x, z): return ((x + R0) / SS, (z + R0) / SS)
    for r in roads:
        c = r['p'] - r['h']
        for i in range(len(r['q']) - 1):
            cc = c[i]
            col = (40, 220, 60) if abs(cc) < 30 else ((255, 220, 0) if cc < 0 and cc > -70 else ((255, 60, 0) if cc <= -70 else (60, 150, 255)))
            d.line([px(*r['q'][i]), px(*r['q'][i + 1])], fill=col, width=3)
    for k, (x, z) in WP.items():
        u, v = px(x, z)
        d.ellipse([u - 4, v - 4, u + 4, v + 4], outline=(255, 255, 255))
        if len(k) == 1:
            d.text((u + 6, v - 6), k, fill=(255, 255, 255))
    im.save(os.path.join(PNG, 'lanes_map.png'))
    Wd, Hd = 1600, 300 * len(roads)
    im = Image.new('RGB', (Wd, Hd), (250, 250, 248))
    d = ImageDraw.Draw(im)
    for k, r in enumerate(roads):
        y0 = 10 + k * 300
        s, h, p = r['s'], r['h'], r['p']
        sx, sy = (Wd - 40) / s[-1], 270 / 900
        def P(a, b): return (20 + a * sx, y0 + 280 - b * sy)
        d.line([P(a, b) for a, b in zip(s, h)], fill=(190, 150, 90), width=1)
        d.line([P(a, b) for a, b in zip(s, p)], fill=(30, 40, 200), width=2)
        for i in r['pins']:
            u, v = P(s[i], h[i])
            d.ellipse([u - 4, v - 4, u + 4, v + 4], outline=(200, 0, 0))
        d.text((24, y0 + 2), r['name'] + '  ' + '-'.join(r['wps']), fill=(0, 0, 0))
    im.save(os.path.join(PNG, 'lanes_profile.png'))
    print('核对图', PNG)
