# 直升机短翼挂点重新量（用户 11-29「直升机挂载位置有问题」）：air2glb.py 的 fit_pylon 沿前后找「薄的面」当短翼，
#   有几架找歪了——AH-1S 左边挂到了起落架滑橇上（高 0.13）、米-24 左翼尖挂到翼尖挡板底下（比右边低 1.9 格）、
#   米-28 内侧挂点挪到了短翼后面 7 格多、外侧一高一低。这里直接在 models/air/<文件>.glb（游戏里导入的就是它）上量：
#   · 在挂点的展向位置 x（两边各量一次），沿前后方向每 0.25 格往下打一条竖直的射线，只认「薄的面」（短翼，厚度 < THIN）
#     而且离地 > 2 格（不认滑橇、轮子、挡板底边）；连成一段的就是那一处的翼弦，挂在弦的中间、贴着下表面
#   · 左右两边量出来的取平均（模型本来是对称的，差得多的说明有一边打到了别的东西：取跟同一侧其他挂点前后位置接近的那一边）
#   python3 -I tools/models/heli_pylons.py [型号…]   → 打印每架的 pyl 表（ImportedAir.lua 里 pyl[型号] 那一项照它改）
import sys, os, re, json
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'snow'))
import gltfio

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
THIN = 2.5
YMIN = 2.0
YMAX = 8.5   # 旋翼桨叶也是薄的（高 11～13 格）：短翼都在这以下

def tris(path):
    prims, _ = gltfio.load(path)
    T = []
    for p in prims:
        T.append(p['pos'][p['idx']])
    return np.concatenate(T, 0)   # (M, 3, 3)：glTF 坐标（Y 朝上），游戏模型坐标一样（原点在地面）

def hits(T, x, z):
    """竖直的射线打在 (x, z)：返回所有交点的高度（从低到高）"""
    ax, az = T[:, 0, 0], T[:, 0, 2]
    bx, bz = T[:, 1, 0], T[:, 1, 2]
    cx, cz = T[:, 2, 0], T[:, 2, 2]
    d = (bz - cz) * (ax - cx) + (cx - bx) * (az - cz)
    ok = np.abs(d) > 1e-12
    d = np.where(ok, d, 1)
    l1 = ((bz - cz) * (x - cx) + (cx - bx) * (z - cz)) / d
    l2 = ((cz - az) * (x - cx) + (ax - cx) * (z - cz)) / d
    l3 = 1 - l1 - l2
    inside = ok & (l1 >= -1e-6) & (l2 >= -1e-6) & (l3 >= -1e-6)
    y = (l1 * T[:, 0, 1] + l2 * T[:, 1, 1] + l3 * T[:, 2, 1])[inside]
    return np.sort(y)

def wing_at(T, x, z):
    """(x, z) 处的短翼：从下往上第一对交点（下表面、上表面）厚度 < THIN、离地 > YMIN；返回下表面高度或 None"""
    y = hits(T, x, z)
    y = y[(y > YMIN) & (y < YMAX)]
    if len(y) < 2:
        return None
    lo = y[0]
    hi = y[y > lo + 0.02]
    if len(hi) == 0:
        return None
    if hi[0] - lo > THIN:
        return None
    return float(lo)

def chords(T, x, z0=-16, z1=12, step=0.25):
    """x 处沿前后所有「是短翼」的连续段：[(z 起, z 止, 中点下表面高)]"""
    zs = np.arange(z0, z1 + 1e-9, step)
    w = [wing_at(T, x, z) for z in zs]
    segs, cur = [], None
    for z, y in zip(zs, w):
        if y is not None:
            if cur is None:
                cur = [z, z]
            else:
                cur[1] = z
        elif cur is not None:
            segs.append(cur)
            cur = None
    if cur is not None:
        segs.append(cur)
    out = []
    for a, b in segs:
        zc = (a + b) / 2
        yc = wing_at(T, x, zc)
        if yc is None:   # 中间正好是个洞：取段里离中点最近的那个点
            best = None
            for z in np.arange(a, b + 1e-9, step):
                yy = wing_at(T, x, z)
                if yy is not None and (best is None or abs(z - zc) < abs(best[0] - zc)):
                    best = (z, yy)
            zc, yc = best
        out.append((float(a), float(b), float(zc), float(yc)))
    return out

if __name__ == '__main__':
    import subprocess
    AIR = open(os.path.join(ROOT, 'src/ReplicatedStorage/ImportedAir.lua'), encoding='utf-8').read()
    want = sys.argv[1:] or ['ah1s', 'ah1w', 'ah64_v2', 'ka52', 'mi24', 'mi28', 'tiger']
    FILE = {'ah64_v2': 'ah64'}
    for key in want:
        m = re.search(r'\n    %s = \{' % key, AIR)
        st = m.start(); en = AIR.find('\n    ', st + 5); body = AIR[st:en]
        i = body.find('pyl = {')
        depth = 0
        for k in range(i + 6, len(body)):
            if body[k] == '{':
                depth += 1
            elif body[k] == '}':
                depth -= 1
                if depth == 0:
                    j = k
                    break
        pyl = body[i:j + 1]
        pts = re.findall(r'\[(\d+)\] = \{ ([-\d.]+), ([-\d.]+), ([-\d.]+) \}', pyl)
        T = tris(os.path.join(ROOT, 'models/air/%s.glb' % FILE.get(key, key)))
        print('==', key, '三角形', len(T))
        for n, y, z, x in pts:
            x, y, z = float(x), float(y), float(z)
            print('  挂点 %s  现在 x %.2f y %.3f z %.3f' % (n, x, y, z))
            for sx in (x, -x):
                print('     x %+.2f 短翼段：' % sx, ['z %.2f～%.2f 中 %.2f 下表面 %.3f' % c for c in chords(T, sx)])
