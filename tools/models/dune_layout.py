# 沙丘地块怎么对着地图、出生点和据点摆哪（12-01 夜：整张图都是沙丘地块，交战区 6 × 6 公里里地形不动，位置挑平缓的地方）
#   python3 -I tools/models/dune_tile.py preview=<tile.npz>        先出高度表
#   python3 -I tools/models/dune_layout.py <tile.npz>              121 种摆法各量一遍（两边出生点多平、差多高、中间挡不挡视线、陡坡占几成），列前 14 名
#   python3 -I tools/models/dune_layout.py <tile.npz> 5,7          照这种摆法挑出生点、五个据点的位置（打印成 MapHoggar.lua 里的那几行）
import sys
import numpy as np
d = np.load(sys.argv[1]); P = d['P']; N = P.shape[0]; L = 22528.0; c = L / N
def H(x, z):
    u, v = (np.asarray(x, dtype=float) / c) % N, (np.asarray(z, dtype=float) / c) % N
    i, j = np.floor(u).astype(int), np.floor(v).astype(int)
    fu, fv = u - i, v - j
    i1, j1 = (i + 1) % N, (j + 1) % N
    return P[i, j] * (1 - fu) * (1 - fv) + P[i1, j] * fu * (1 - fv) + P[i, j1] * (1 - fu) * fv + P[i1, j1] * fu * fv
def slope(x, z, e=44.0):
    return np.degrees(np.arctan(np.hypot((H(x + e, z) - H(x - e, z)) / (2 * e), (H(x, z + e) - H(x, z - e)) / (2 * e))))
def flat_spot(cx, cz, rx, rz, R=320, step=88):
    best = None
    for x in np.arange(cx - rx, cx + rx + 1, step):
        for z in np.arange(cz - rz, cz + rz + 1, step):
            xs, zs = np.meshgrid(np.arange(x - R, x + R + 1, 80), np.arange(z - R, z + R + 1, 80), indexing='ij')
            hh = H(xs, zs); s = slope(xs, zs)
            score = s.max() + 0.05 * (hh.max() - hh.min())
            if best is None or score < best[0]: best = (score, float(x), float(z), float(s.max()), float(hh.max() - hh.min()), float(H(x, z)))
    return best
def los_blocked(a, b, up=9.0):
    t = np.linspace(0, 1, 400)
    lx, lz = a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t
    ly = (a[5] + up) + ((b[5] + up) - (a[5] + up)) * t
    return float((H(lx, lz) > ly).mean())
if len(sys.argv) < 3:
    res = []
    for ox in range(11):
        for oz in range(11):
            X0, Z0 = ox * 2048.0, oz * 2048.0
            a = flat_spot(X0, Z0 + 7400, 1500, 500); b = flat_spot(X0, Z0 - 7400, 1500, 500)
            xs, zs = np.meshgrid(np.arange(-8400, 8401, 176) + X0, np.arange(-8400, 8401, 176) + Z0, indexing='ij')
            s = slope(xs, zs); hh = H(xs, zs)
            res.append((ox, oz, a, b, float((s > 24).mean()), float((s < 12).mean()), float(hh.std()), los_blocked(a, b), float(hh.min()), float(hh.max())))
    def key(r):
        ox, oz, a, b, steep, gentle, sd, blocked, lo, hi = r
        return a[3] + b[3] + 0.02 * abs(a[5] - b[5]) + (0 if blocked > 0.15 else 20) + 40 * abs(steep - 0.03)
    res.sort(key=key)
    for r in res[:14]:
        ox, oz, a, b, steep, gentle, sd, blocked, lo, hi = r
        print('摆法 %2d,%2d | 攻 (%.0f, %.0f) 最陡 %.1f° 高差 %.0f 高 %.0f | 守 (%.0f, %.0f) 最陡 %.1f° 高差 %.0f 高 %.0f | 陡坡 %.1f%% 缓坡 %.0f%% 高度标准差 %.0f 视线挡住 %.0f%% 高度 %.0f～%.0f' % (
            ox, oz, a[1] - ox * 2048, a[2] - oz * 2048, a[3], a[4], a[5], b[1] - ox * 2048, b[2] - oz * 2048, b[3], b[4], b[5], steep * 100, gentle * 100, sd, blocked * 100, lo, hi))
    sys.exit(0)
ox, oz = [int(v) for v in sys.argv[2].split(',')]
X0, Z0 = ox * 2048.0, oz * 2048.0
def W(sp): return (sp[1] - X0, sp[2] - Z0)
atk = flat_spot(X0, Z0 + 7400, 1500, 500, R=320)
dfn = flat_spot(X0, Z0 - 7400, 1500, 500, R=320)
print('攻方出生 (%.0f, %.0f)：320 格以内最陡 %.1f°、高差 %.0f、高 %.0f' % (*W(atk), atk[3], atk[4], atk[5] + 12))
print('守方出生 (%.0f, %.0f)：320 格以内最陡 %.1f°、高差 %.0f、高 %.0f；两边视线挡住 %.0f%%' % (*W(dfn), dfn[3], dfn[4], dfn[5] + 12, los_blocked(atk, dfn) * 100))
ax, az = W(atk); bx, bz = W(dfn)
# 五个据点：照两边出生点连线分五段，左右错开（A 靠攻方、E 靠守方、C 正中，B 西、D 东），各在附近 ±900 格里挑 150 格以内最平的
want = { 'A': (-2400, 0.25), 'B': (-4300, 0.44), 'C': (0, 0.5), 'D': (4500, 0.56), 'E': (2200, 0.75) }
pts = {}
for k, (sx, t) in want.items():
    cx, cz = ax + (bx - ax) * t + sx, az + (bz - az) * t
    sp = flat_spot(cx + X0, cz + Z0, 900, 900, R=150, step=88)
    pts[k] = sp
    print('据点 %s (%.0f, %.0f)：150 格以内最陡 %.1f°、高差 %.0f、高 %.0f' % (k, *W(sp), sp[3], sp[4], sp[5] + 12))
print('MapHoggar.lua：')
print('  atk = { x = %.0f, z = %.0f }, def = { x = %.0f, z = %.0f }' % (ax, az, bx, bz))
print('  ' + ', '.join('%s = { %.0f, %.0f }' % (k, *W(v)) for k, v in pts.items()))
