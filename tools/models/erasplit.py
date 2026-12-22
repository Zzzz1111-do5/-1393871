#!/usr/bin/env python3
# Roblox全面大战场——把坦克原模型上自带的爆反一块一块认出来、单独切成网格块（用户 12-03：「精准识别我们的坦克的建模等每一块爆反等精确位置
#   然后把那一块建模单独截取 然后做出爆反效果」）。
#   原模型里一块爆反砖（或者一片侧裙板）基本都是一个独立的连通块（和车体不共顶点）：按「哪个区域 + 多大」的规则（SPEC）把它们挑出来，
#   挨着的螺栓、压条这些小件并进所在的那块；每块算出朝外的法线、宽 / 高 / 厚、贴着车身那一面的中心。
#   写回 GLB：
#     · 被切过的原块改名（Body_3 → Body_3x，元数据 rep = { "Body_3" }：Studio 里没重新导入就照旧用旧块，爆反还是老样子）；
#     · 每块爆反一个节点（Body_E12 / Turret_E7，元数据 k = "era"）：平时不画，这一组有块被炸掉了才换上（VehModels.eraBlown）；
#     · 同一区同一侧的块再合成一个节点（Body_Gsk1 / Turret_Gtf0，k = "erag"）：没挨打的车只多这几块零件（不卡）。
#   每块的几何写进 tools/models/erabricks.json（eralayout.py 生成 EraMeta 时「原车自带」的区直接用这些块，不再按网格估）。
#   用法（仓库根目录）：
#     python3 -I tools/models/erasplit.py <键> scan out=<前缀>      # 列出像爆反砖的连通块（按大小归类）、画带编号的图，定规则用
#     python3 -I tools/models/erasplit.py <键> preview out=<前缀>   # 按 SPEC 的规则挑，画出来核对（每块一种颜色，别的灰）
#     python3 -I tools/models/erasplit.py <键> write                 # 写 GLB、ImportedMeta、erabricks.json
#   永远从切之前的原样开始（SPEC 里的 orig = git blob），可以反复调规则重跑。
import colorsys, io, json, os, re, subprocess, sys, tempfile
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glbio, zrender

ROOT = os.getcwd()
META = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'ImportedMeta.lua')
BRICKS = os.path.join(ROOT, 'tools', 'models', 'erabricks.json')

# 每型：orig 切之前的 GLB（git blob），rules 一条条规则（先写的先挑）：
#   z 区（tf 炮塔正面、ts 炮塔侧面、gl 首上、sk 侧裙板、lf 下首、tr 炮塔顶）、g 组（Body / Turret）、
#   box 连通块包围盒中心要落在的盒子 [x0, y0, z0, x1, y1, z1]（sym：x 按绝对值比，左右两边一起挑）、
#   a / b / c 连通块自己的三个尺寸（从大到小）的范围、tris 三角形数范围、parts 只在这几块里找、
#   merge 同一条规则挑出来的连通块，包围盒放大这么多以后碰着的并成一块（一块砖拆成几个面建的）、
#   ids / skip 点名要 / 不要的连通块（scan 图上的编号）
SPEC = {
    # T-72B3（MirzaArrafiERV_45）：模型里爆反是单独的材质（bronya = 装甲）——
    #   炮塔正面 9 块接触-5 楔形块（Turret_4，每块 22 个三角形；左 4 右 5，右边让开探照灯）、
    #   首上 46 块（Body_1，0.87 × 0.40 × 0.21 格的砖，顺着斜面排五排）、两侧侧裙各 13 个爆反盒（Body_1，约 1.6 × 0.9 × 0.27）；
    #   首上砖面上的车号贴花（Body_2，两个三角形的小片）跟着它底下那块
    't72b3': {'orig': '25c30004abcd05341fb6e6faf593a62a8102887b', 'rules': [
        {'z': 'tf', 'ids': [491, 494, 495, 496, 497, 498, 499, 500, 501], 'att': False},   # 楔形块底下的支座、圆垫片留在炮塔上（块炸飞了露出来）
        {'z': 'gl', 'parts': ['Body_1'], 'box': [-2.9, 2.5, -9.1, 2.9, 4.2, -5.4], 'a': (0.8, 0.95), 'b': (0.33, 0.5), 'c': (0.1, 0.27)},
        {'z': 'sk', 'parts': ['Body_1'], 'sym': True, 'box': [4.9, 2.4, -9.2, 5.6, 3.3, 3.2], 'a': (1.1, 1.75), 'b': (0.6, 1.05), 'c': (0.15, 0.4), 'merge': (0.3, 0.4, 0.3)},
        {'extra': True, 'parts': ['Body_2'], 'box': [-2.9, 2.5, -9.1, 2.9, 4.2, -5.4], 'near': (0.45, 0.25, 0.45)},
        {'extra': True, 'ids': [486], 'near': (0.4, 0.4, 0.4)},
    ]},
    # T-90M（mansoorsajidp）：炮塔正面每侧 4 块「化石」楔形模块（Turret_1 的块身 + Turret_7 的顶面片）、炮两边各 1 块方盒、
    #   炮塔顶 12 块扁盒（Turret_1 的盒身 + Turret_4 的顶面片 + 压条）；首上两排 14 块（第一排 8 块，第二排 6 块——贴着斜面的薄片，
    #   中间 4 块是「框 + 三条面」拼的）；两侧侧裙各 7 节（每节上板 + 中板，下面的橡胶帘跟着这一节）——后面发动机舱外是栅栏不是爆反
    't90m': {'orig': 'f9f9e06a01245842f825234cd827585615302600', 'rules': [
        {'z': 'tf', 'ids': [6832, 6834, 6843, 6866, 7142, 7175, 7188, 7194, 6967, 7094], 'grab': {'obb': 0.08}},
        {'z': 'tr', 'ids': [6844, 6864, 7037, 7042, 7062, 7073, 7080, 7103, 7105, 7111, 7139, 7167], 'grab': {'obb': 0.08}},
        {'z': 'gl', 'ids': [3831, 3833, 3834, 3835, 3836, 3837, 3838, 3839, 3832, 3840, 3544, 3561, 80, 3601], 'grab': {'obb': 0.09}, 'att_any': True},   # 两头那两块上面立着车灯，跟着走
        {'z': 'sk', 'g': 'Body', 'sym': True, 'box': [4.7, 2.4, -10.2, 5.0, 4.3, 4.7], 'a': (1.9, 2.3), 'b': (0.6, 1.4), 'c': (0, 0.12), 'merge': (0.3, 2.0, 0.3), 'open': True},
        {'extra': True, 'g': 'Body', 'sym': True, 'box': [4.7, 1.4, -8.0, 5.0, 2.3, 4.7], 'a': (1.9, 2.3), 'b': (0.6, 1.2), 'c': (0, 0.12), 'near': (0.3, 1.6, 0.3)},
    ]},
    # T-80U（javanilga）：炮塔正面一圈「接触-5」裙片 8 片（Turret_1，每片 50 个三角形；右边让开探照灯）、炮塔顶 22 块（盒身 + 盖板两个连通块一块）、
    #   首上 10 片盖板、两侧侧裙各前三节（带卡箍的那三节；有三节在模型里和挡泥板 / 后面的裙板连成一整块，沿板缝切开）
    't80u': {'orig': '9f55f30492e83470e22a4c6eb5ec97d75b57cdfd', 'rules': [
        {'z': 'tf', 'parts': ['Turret_1'], 'box': [-5, 4.0, -4.6, 5, 4.5, -0.5], 'a': (1.1, 1.3), 'b': (0.9, 1.2), 'c': (0.1, 0.2), 'tris': (50, 50)},
        {'z': 'tr', 'parts': ['Turret_1'], 'box': [-2.6, 5.4, -1.6, 2.6, 5.95, 3.3], 'a': (0.7, 0.9), 'b': (0.35, 0.5), 'c': (0, 0.2), 'tris': (8, 16), 'merge': (0.12, 0.16, 0.12)},
        {'z': 'tr', 'ids': [491, 494], 'merge': (0.2, 0.2, 0.2)},
        {'z': 'gl', 'ids': [170, 184, 197, 130, 207, 172, 185, 198, 132, 208]},
        {'z': 'sk', 'ids': [319, 320, 13], 'open': True},
        {'z': 'sk', 'cut': 0, 'box': [-5.06, 1.62, -8.55, -4.70, 3.53, -5.95], 'open': True},     # 左边第一节：和挡泥板连成一块，沿板缝切
        {'z': 'sk', 'cut': 14, 'box': [-5.06, 1.60, -3.38, -4.70, 3.70, -0.80], 'open': True},     # 左右第三节：和后面的裙板连成一块，沿板缝切
        {'z': 'sk', 'cut': 321, 'box': [4.70, 1.60, -3.38, 5.06, 3.70, -0.80], 'open': True},
        {'extra': True, 'parts': ['Body_1'], 'sym': True, 'box': [4.85, 1.6, -8.75, 5.15, 3.45, -0.6], 'a': (0.05, 0.7), 'near': (0.45, 1.15, 1.4)},   # 板上的卡箍、挂钩
    ]},
    # BMPT「终结者」（rran81）：首上两排各 6 块（Body_2，10 个三角形的盒；外面的框不算）、两侧各 12 个爆反盒（Body_2，厚 0.3～0.4、高 1.4～1.75、长 0.74），
    #   每个盒外面两条绑带跟着它；盒后面的裙板框不算
    'bmpt': {'orig': '861fe4378d6b53d63c9a3b10c86db6eb6eccfb29', 'rules': [
        {'z': 'gl', 'ids': [68, 73, 75, 79, 81, 83, 69, 74, 76, 80, 82, 84]},
        {'z': 'sk', 'parts': ['Body_2'], 'sym': True, 'box': [4.85, 2.4, -7.6, 5.2, 3.0, 2.8], 'a': (1.35, 1.8), 'b': (0.7, 0.85), 'c': (0.25, 0.45), 'tris': (12, 20)},
        {'extra': True, 'parts': ['Body_2'], 'sym': True, 'box': [4.8, 2.6, -7.6, 5.0, 3.0, 2.8], 'a': (1.6, 2.1), 'b': (0.3, 0.52), 'c': (0.05, 0.1), 'tris': (8, 12), 'near': (0.3, 0.4, 0.3)},
    ]},
    # M1A2 SEPv2（Muhamad Mirza Arrafi）：两侧侧裙各两排 ARAT 瓦——每块 = 里面的方盒（Body_16）+ 外面的弯瓦（Body_18）+ 顶上的压条、两条绑带
    'm1a2dc': {'orig': 'ce5722576bf0b6e23acdc8e8b172cf06c61d0798', 'rules': [
        {'z': 'sk', 'parts': ['Body_16', 'Body_17'], 'sym': True, 'box': [5.2, 1.9, -8.6, 5.6, 3.5, 7.2], 'a': (0.95, 1.4), 'b': (0.85, 1.35), 'c': (0.45, 0.6), 'tris': (18, 32),
         'grab': {'aabb': (0.6, 0.0, 0.0), 'max': 1.3, 'amax': 1.3}},   # amax：裙板顶上一米多长的压条不是哪一块瓦的，不收
    ]},
}


def components(P, idx, tol=2e-3):
    """按位置焊接（tol 格）以后的连通块：返回每个三角形的块号、块数"""
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    q = np.round(P / tol).astype(np.int64)
    _, inv = np.unique(q, axis=0, return_inverse=True)
    inv = inv.reshape(-1)
    tri = inv[idx]
    n = int(inv.max()) + 1
    r = np.concatenate([tri[:, 0], tri[:, 1]])
    c = np.concatenate([tri[:, 1], tri[:, 2]])
    g = coo_matrix((np.ones(len(r), np.int8), (r, c)), shape=(n, n))
    k, lab = connected_components(g, directed=False)
    return lab[tri[:, 0]], k


def obb(pts):
    c = pts.mean(axis=0)
    X = pts - c
    w, v = np.linalg.eigh(X.T @ X / max(len(pts), 1))
    v = v[:, np.argsort(-w)]
    pr = X @ v
    mn, mx = pr.min(axis=0), pr.max(axis=0)
    return c + v @ ((mn + mx) / 2), v, mx - mn


class Comp:
    __slots__ = ('uid', 'mi', 'part', 'grp', 'tris', 'lo', 'hi', 'c', 'size', 'ax', 'oc', 'ext', 'area', 'nsum', 'pts')


def make_comp(m, mi, pn, grp, ti, uid):
    c = Comp()
    vi = np.unique(m.idx[ti].reshape(-1))
    pts = m.P[vi]
    T = m.P[m.idx[ti]]
    nrm = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]) / 2
    c.uid, c.mi, c.part, c.grp, c.tris = uid, mi, pn, grp, ti
    c.lo, c.hi = pts.min(axis=0), pts.max(axis=0)
    c.c = (c.lo + c.hi) / 2
    c.oc, c.ax, sz = obb(pts)
    c.ext = sz
    c.pts = pts
    c.size = np.sort(sz)[::-1]
    c.area = float(np.linalg.norm(nrm, axis=1).sum())
    c.nsum = nrm.sum(axis=0)
    return c


def load(key):
    sp = SPEC.get(key, {})
    path = os.path.join(ROOT, 'models', 'veh', key + '.glb')
    if sp.get('orig'):
        raw = subprocess.run(['git', '-C', ROOT, 'cat-file', 'blob', sp['orig']], capture_output=True, check=True).stdout
        path = os.path.join(tempfile.gettempdir(), 'erasplit_%s_orig.glb' % key)
        open(path, 'wb').write(raw)
    J, BIN = glbio.read_glb(path)
    ms = glbio.meshes(J, BIN)
    comps = []
    for mi, m in enumerate(ms):
        pn = glbio.part_name(m.node)
        grp = 'Body' if pn.startswith('Body') else 'Turret' if pn.startswith('Turret') else None
        if grp is None or len(m.idx) == 0:
            continue
        tl, k = components(m.P, m.idx)
        order = np.argsort(tl, kind='stable')
        bounds = np.searchsorted(tl[order], np.arange(k + 1))
        for ci in range(k):
            comps.append(make_comp(m, mi, pn, grp, order[bounds[ci]:bounds[ci + 1]], len(comps)))
    return J, BIN, ms, comps


def match(c, r):
    if c.uid in r.get('skip', ()):
        return False
    if 'ids' in r:
        return c.uid in r['ids']
    if r.get('g') and c.grp != r['g']:
        return False
    if r.get('parts') and c.part not in r['parts']:
        return False
    if 'box' not in r:
        return False
    b = r['box']
    x = abs(c.c[0]) if r.get('sym') else c.c[0]
    if not (b[0] <= x <= b[3] and b[1] <= c.c[1] <= b[4] and b[2] <= c.c[2] <= b[5]):
        return False
    for k, sz in zip('abc', c.size):
        if k in r and not (r[k][0] <= sz <= r[k][1]):
            return False
    if 'tris' in r and not (r['tris'][0] <= len(c.tris) <= r['tris'][1]):
        return False
    return True


def track_parts(key):
    """履带那几块（TrackLoops.lua 的 trk）：会转的履带按名字找它们，不能动"""
    try:
        txt = open(os.path.join(ROOT, 'src', 'ReplicatedStorage', 'TrackLoops.lua'), encoding='utf-8').read()
    except OSError:
        return set()
    m = re.search(r'\n  %s = \{.*?trk = \{([^}]*)\}' % key, txt)
    return set(re.findall(r'"(\w+)"', m.group(1))) if m else set()


ZORDER = {'tf': 0, 'ts': 1, 'tr': 2, 'tb': 3, 'gl': 4, 'lf': 5, 'sk': 6, 'sr': 7}
GROUP_MAX = 14   # 一组（同一区同一侧）最多多少块；多了按前后再分段——一块被炸，只有它那一组换成一块块的


def select(key, comps, ms=None):
    """按规则挑：返回砖的表 [{ z 区, g 组, core 算几何的连通块, extra 只跟着走的（贴花、绑带、橡胶帘、螺栓）, open 后面是空的 }]，已排好序、分好组"""
    sp = SPEC[key]
    keep = track_parts(key) | set(sp.get('keep', ()))
    pool = [c for c in comps if c.part not in keep]
    taken = {}
    bricks = []
    for ri, r in enumerate(sp['rules']):
        if r.get('extra'):
            continue
        if 'cut' in r:   # 和别的东西连成一个连通块的那一节（裙板）：把三个顶点都落在盒子里的三角形切出来单算一块
            src = next((c for c in pool if c.uid == r['cut']), None)
            if src is None or ms is None:
                print('  规则 %d：要切的连通块 #%s 没找到' % (ri, r['cut']))
                continue
            m = ms[src.mi]
            lo, hi = np.array(r['box'][:3]) - 0.012, np.array(r['box'][3:]) + 0.012
            V = m.P[m.idx[src.tris]]
            inb = np.all((V >= lo) & (V <= hi), axis=(1, 2))
            if inb.sum() < 2 or inb.all():
                print('  规则 %d：从 #%d 切出 %d / %d 个三角形，不对' % (ri, src.uid, int(inb.sum()), len(inb)))
                continue
            nc = make_comp(m, src.mi, src.part, src.grp, src.tris[inb], 100000 + ri)
            rest = make_comp(m, src.mi, src.part, src.grp, src.tris[~inb], src.uid)
            for k in Comp.__slots__:
                setattr(src, k, getattr(rest, k))
            pool.append(nc)
            comps.append(nc)
            taken[nc.uid] = len(bricks)
            bricks.append({'z': r['z'], 'g': nc.grp, 'core': [nc], 'extra': [], 'rule': ri, 'open': bool(r.get('open')), 'nh': r.get('n')})
            continue
        hit = [c for c in pool if c.uid not in taken and match(c, r)]
        if 'ids' in r:
            miss = set(r['ids']) - {c.uid for c in hit}
            if miss:
                print('  规则 %d：点名的连通块没找到 / 已被别的规则挑走：%s' % (ri, sorted(miss)))
        groups = [[c] for c in hit]
        tol = r.get('merge')
        if tol is not None and len(hit) > 1:
            par = list(range(len(hit)))

            def find(a):
                while par[a] != a:
                    par[a] = par[par[a]]
                    a = par[a]
                return a
            C = np.array([c.c for c in hit])
            for i in range(len(hit)):
                near = np.nonzero(np.all(np.abs(C - C[i]) <= np.array(tol), axis=1))[0]
                for j in near:
                    ra, rb = find(i), find(int(j))
                    if ra != rb:
                        par[rb] = ra
            gm = {}
            for i, c in enumerate(hit):
                gm.setdefault(find(i), []).append(c)
            groups = list(gm.values())
        first = len(bricks)
        for g in groups:
            for c in g:
                taken[c.uid] = len(bricks)
            bricks.append({'z': r['z'], 'g': g[0].grp, 'core': list(g), 'extra': [], 'rule': ri, 'open': bool(r.get('open')), 'nh': r.get('n')})
        gb = r.get('grab')
        if gb:   # 块身上的顶面片、压条、里外两层：落在种子块的盒子里的别的连通块并进来
            for bi in range(first, len(bricks)):
                b = bricks[bi]
                seed = max(b['core'], key=lambda c: c.area)
                for c in pool:
                    if c.uid in taken or c.grp != b['g'] or c.size[0] > min(seed.size[0] * gb.get('max', 1.08), gb.get('amax', 1e9)):
                        continue
                    if 'obb' in gb:
                        q = np.abs((c.pts - seed.oc) @ seed.ax)
                        inside = bool(np.all(q <= seed.ext / 2 + gb['obb']))
                    else:
                        m = np.array(gb['aabb'])
                        inside = bool(np.all(c.c >= seed.lo - m) and np.all(c.c <= seed.hi + m))
                    if inside:
                        b['core'].append(c)
                        taken[c.uid] = bi
    for b in bricks:
        b['lo'] = np.min([c.lo for c in b['core']], axis=0)
        b['hi'] = np.max([c.hi for c in b['core']], axis=0)
        b['cen'] = (b['lo'] + b['hi']) / 2
    # 只跟着走的（extra 规则）：离哪块最近（三个方向各不超过 near）就跟哪块
    for ri, r in enumerate(sp['rules']):
        if not r.get('extra'):
            continue
        near = np.array(r.get('near', (0.3, 0.3, 0.3)))
        n = 0
        for c in pool:
            if c.uid in taken or not match(c, r):
                continue
            best, bd = None, 1e9
            for bi, b in enumerate(bricks):
                if b['g'] != c.grp:
                    continue
                d = np.abs(c.c - b['cen'])
                if np.all(d <= near) and d.sum() < bd:
                    best, bd = bi, d.sum()
            if best is not None:
                bricks[best]['extra'].append(c)
                taken[c.uid] = best
                n += 1
        if n == 0:
            print('  规则 %d（跟着走的）：一个都没挂上' % ri)
    # 贴在砖上的小件（螺栓、把手）：没被挑走、最大尺寸不到 att_max、所有顶点都落在砖的某个连通块自己的盒子（主轴方向，放大 att 格）里的，也跟着走
    #   （不用整块砖的轴对齐包围盒：斜着摆的楔形块包围盒很松，会把炮塔上别的小零件带走）
    att, att_max = sp.get('att', 0.06), sp.get('att_max', 0.34)
    small = [c for c in pool if c.uid not in taken and c.size[0] <= att_max]
    if small and bricks and att > 0:
        sc = np.array([c.c for c in small])
        for bi, b in enumerate(bricks):
            rr = sp['rules'][b['rule']]
            if rr.get('att') is False:
                continue
            same = {c.part for c in b['core']}
            near = np.nonzero(np.all(sc >= b['lo'] - att, axis=1) & np.all(sc <= b['hi'] + att, axis=1))[0]
            for i in near:
                c = small[i]
                if c.uid in taken or c.grp != b['g'] or (c.part not in same and not rr.get('att_any')):   # 默认只收和砖同一块网格（同一种材质）里的小件
                    continue
                for seed in b['core']:
                    if np.all(np.abs((c.pts - seed.oc) @ seed.ax) <= seed.ext / 2 + att):
                        taken[c.uid] = bi
                        b['extra'].append(c)
                        break
    # 排序（区 → 左右 → 前后 → 上下）、分组（同一区同一侧一组，太多的按前后分段）
    def side(b):
        return 'L' if b['cen'][0] < -0.25 else 'R' if b['cen'][0] > 0.25 else 'C'
    bricks.sort(key=lambda b: (ZORDER.get(b['z'], 9), side(b), round(float(b['cen'][2]), 2), round(float(b['cen'][1]), 2), round(float(b['cen'][0]), 2)))
    by = {}
    for b in bricks:
        by.setdefault(b['z'] + side(b), []).append(b)
    for gid, lst in by.items():
        n = int(np.ceil(len(lst) / GROUP_MAX))
        for i, b in enumerate(lst):
            b['eg'] = gid if n == 1 else '%s%d' % (gid, i * n // len(lst) + 1)
    for k, b in enumerate(bricks):
        b['k'] = k + 1
    return bricks


def geometry(b, ms, tur):
    """一块砖的几何：c 贴着车身那一面的中心、n 朝外、u 宽方向（水平）、w h t（只按 core 算）"""
    P = np.concatenate([c.pts for c in b['core']])
    lo, hi = P.min(axis=0), P.max(axis=0)
    cen = (lo + hi) / 2
    _, ax, sz = obb(P)
    # 朝外的大致方向：车体侧面的从车体中线往外，首上朝上朝前，下首朝前，炮塔上的从炮塔转轴往外，炮塔顶朝上
    z = b['z']
    if z == 'gl':
        out = np.array([0.0, 1.0, -0.6])
    elif z == 'lf':
        out = np.array([0.0, -0.3, -1.0])
    elif z == 'tr':
        out = np.array([0.0, 1.0, 0.0])
    elif b['g'] == 'Turret':
        out = np.array([cen[0] - tur[0], 0.0, cen[2] - tur[2]])
    else:
        out = np.array([cen[0], 0.0, 0.0])
    ln = np.linalg.norm(out)
    out = out / ln if ln > 1e-6 else np.array([0.0, 1.0, 0.0])
    if b.get('nh') is not None:
        n = np.array(b['nh'], float)
        n /= np.linalg.norm(n)
    else:
        order = np.argsort(sz)
        if sz[order[0]] <= 0.6 * sz[order[1]] and abs(ax[:, order[0]] @ out) > 0.35:
            n = ax[:, order[0]]          # 扁的：最薄的那根主轴就是法线
            if n @ out < 0:
                n = -n
        else:
            n = out                      # 不扁（楔形块、方盒）：就按朝外的方向摆盒子
    up = np.array([0.0, 1.0, 0.0])
    u = np.cross(up, n)
    if np.linalg.norm(u) < 0.2:
        u = np.array([1.0, 0.0, 0.0]) - n * n[0]
    u /= np.linalg.norm(u)
    v = np.cross(n, u)
    pu, pv, pn_ = P @ u, P @ v, P @ n
    w, h, t = pu.max() - pu.min(), pv.max() - pv.min(), pn_.max() - pn_.min()
    c = u * (pu.max() + pu.min()) / 2 + v * (pv.max() + pv.min()) / 2 + n * pn_.min()
    return {'c': c, 'n': n, 'u': u, 'w': float(w), 'h': float(h), 't': float(t)}


def turpiv(key):
    s = open(META, encoding='utf-8').read()
    i = s.find('    %s = {' % key)
    line = s[i:s.find('\n', i)]
    m = re.search(r', tur = \{ ([\d.\-]+), ([\d.\-]+), ([\d.\-]+) \}', line)
    return np.array([float(m.group(1)), float(m.group(2)), float(m.group(3))]) if m else np.array([0.0, 4.0, 0.0])


def render(ms, comps, colorOf, out, views, px, box=None, labels=None, groups=('Body', 'Turret', 'Gun')):
    """colorOf(comp) → (r, g, b) 或 None（灰）；labels { uid: 文字 }"""
    from PIL import Image, ImageDraw
    T_all, C_all, I_all = [], [], []
    done = set()
    for c in comps:
        m = ms[c.mi]
        T = m.P[m.idx[c.tris]]
        col = colorOf(c)
        T_all.append(T)
        C_all.append(np.tile(np.array(col if col is not None else (118, 122, 126), float), (len(T), 1)))
        I_all.append(np.full(len(T), c.uid))
        done.add(c.mi)
    for mi, m in enumerate(ms):   # 别的块（炮管、车轮……）画成深灰
        pn = glbio.part_name(m.node)
        if mi in done or len(m.idx) == 0 or pn.startswith('Int') or not any(pn.startswith(g) for g in groups + ('W',)):
            continue
        T = m.P[m.idx]
        T_all.append(T)
        C_all.append(np.tile(np.array((84, 86, 90), float), (len(T), 1)))
        I_all.append(np.full(len(T), -1))
    T, C, ID = np.concatenate(T_all), np.concatenate(C_all), np.concatenate(I_all)
    if box is not None:
        lo, hi = np.array(box[:3]), np.array(box[3:])
        k = np.all(T.max(axis=1) >= lo, axis=1) & np.all(T.min(axis=1) <= hi, axis=1)
        T, C, ID = T[k], C[k], ID[k]
    panels = []
    for v in views:
        img, idb, info = zrender.raster(T, C, v, px, box, True, ID)
        im = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))
        d = ImageDraw.Draw(im)
        zrender.ticks(d, info, px)
        if labels:
            u, cnt = np.unique(idb[idb >= 0], return_counts=True)
            for uid, n in zip(u, cnt):
                s = labels.get(int(uid))
                if s and n >= 40:
                    ys, xs = np.nonzero(idb == uid)
                    x, y = float(xs.mean()), float(ys.mean())
                    d.text((x - 3 * len(s) + 1, y - 4), s, fill=(0, 0, 0))
                    d.text((x - 3 * len(s), y - 5), s, fill=(255, 255, 255))
        d.text((14, 4), v, fill=(255, 255, 0))
        panels.append(im)
    W = max(p.size[0] for p in panels)
    H = sum(p.size[1] for p in panels) + 6 * (len(panels) - 1)
    sheet = Image.new('RGB', (W, H), (6, 6, 8))
    y = 0
    for p in panels:
        sheet.paste(p, (0, y))
        y += p.size[1] + 6
    sheet.save(out)
    return sheet.size


def hue(i, s=0.85, v=1.0):
    r, g, b = colorsys.hsv_to_rgb((i * 0.61803) % 1.0, s, v)
    return (r * 255, g * 255, b * 255)


def scan(key, opt):
    """像砖的连通块（大小在 lim 里）按大小归类列出来；画带编号的图"""
    J, BIN, ms, comps = load(key)
    lim = {'a': (float(opt.get('a0', 0.45)), float(opt.get('a1', 3.2))), 'b': (float(opt.get('b0', 0.25)), float(opt.get('b1', 2.2))),
           'c': (float(opt.get('c0', 0.0)), float(opt.get('c1', 1.0)))}
    tmax = int(opt.get('tmax', 600))
    box = [float(x) for x in opt['box'].split(',')] if 'box' in opt else None

    def like(c):
        if not all(lim[k][0] <= s <= lim[k][1] for k, s in zip('abc', c.size)) or len(c.tris) > tmax:
            return False
        if box is not None and not (np.all(c.c >= box[:3]) and np.all(c.c <= box[3:])):
            return False
        return True
    cand = [c for c in comps if like(c)]
    print('%s：%d 个连通块，像砖的 %d 个' % (key, len(comps), len(cand)))
    if opt.get('list') == '1':
        for c in sorted(cand, key=lambda c: (c.grp, np.sign(round(c.c[0], 1)), round(c.c[2], 1), c.c[1])):
            print('  #%-5d %-10s c=(%6.2f %5.2f %6.2f) %.2f×%.2f×%.2f 三角 %d' % (c.uid, c.part, *c.c, *c.size, len(c.tris)))
    cls = {}
    for c in cand:
        k = (c.grp, round(c.size[0] * 5) / 5, round(c.size[1] * 5) / 5, round(c.size[2] * 10) / 10)
        cls.setdefault(k, []).append(c)
    for k, lst in sorted(cls.items(), key=lambda kv: (kv[0][0], -len(kv[1]))):
        if len(lst) < int(opt.get('minn', 2)):
            continue
        cs = np.array([c.c for c in lst])
        parts = sorted({c.part for c in lst})
        print('  %-6s %.1f×%.1f×%.1f ×%-3d x[%6.2f %6.2f] y[%5.2f %5.2f] z[%6.2f %6.2f] 三角 %d~%d %s 例 #%d' % (
            k[0], k[1], k[2], k[3], len(lst), cs[:, 0].min(), cs[:, 0].max(), cs[:, 1].min(), cs[:, 1].max(), cs[:, 2].min(), cs[:, 2].max(),
            min(len(c.tris) for c in lst), max(len(c.tris) for c in lst), ','.join(parts), lst[0].uid))
    if 'out' in opt:
        cu = {c.uid for c in cand}
        size = render(ms, comps, lambda c: hue(c.uid, 0.5 + 0.45 * ((c.uid * 0.37) % 1)) if c.uid in cu else None, opt['out'] + '.png',
                      opt.get('views', 'top,side,front').split(','), float(opt.get('px', 60)), box,
                      {c.uid: str(c.uid) for c in cand} if opt.get('label', '1') == '1' else None)
        print('  图', opt['out'] + '.png', size)


def zones(key, opt):
    """三张带编号的图（炮塔、首上、两侧），定规则用：<out>_tur.png / _gl.png / _sk.png"""
    J, BIN, ms, comps = load(key)
    lo = {g: np.min([c.lo for c in comps if c.grp == g], axis=0) for g in ('Body', 'Turret')}
    hi = {g: np.max([c.hi for c in comps if c.grp == g], axis=0) for g in ('Body', 'Turret')}
    hl = hi['Body'][2] - lo['Body'][2]
    jobs = {
        'tur': (['top', 'front'], [lo['Turret'][0] - 0.3, lo['Turret'][1] - 0.2, lo['Turret'][2] - 0.3, hi['Turret'][0] + 0.3, hi['Turret'][1] + 0.2, min(hi['Turret'][2], lo['Turret'][2] + 9.5)], (0.4, 0.25)),
        'tur2': (['side', 'side2'], [lo['Turret'][0] - 0.3, lo['Turret'][1] - 0.2, lo['Turret'][2] - 0.3, hi['Turret'][0] + 0.3, hi['Turret'][1] + 0.2, hi['Turret'][2] + 0.3], (0.4, 0.25)),
        'gl': (['top', 'front'], [lo['Body'][0] - 0.2, 1.0, lo['Body'][2] - 0.2, hi['Body'][0] + 0.2, lo['Turret'][1] + 0.6, lo['Body'][2] + hl * 0.36], (0.3, 0.2)),
        'sk': (['side', 'side2'], [lo['Body'][0] - 0.2, 0.8, lo['Body'][2] - 0.2, hi['Body'][0] + 0.2, lo['Turret'][1] + 0.8, hi['Body'][2] + 0.2], (0.7, 0.4)),
    }
    only = opt.get('only')
    for name, (views, box, (a0, b0)) in jobs.items():
        if only and name not in only.split(','):
            continue
        span = max(box[3] - box[0], box[5] - box[2])
        px = float(opt.get('px', 0)) or min(130.0, 1500.0 / span)

        def like(c):
            return a0 <= c.size[0] <= 4.5 and b0 <= c.size[1] <= 3.2 and c.size[2] <= 1.2 and len(c.tris) <= 900 and np.all(c.c >= box[:3]) and np.all(c.c <= box[3:])
        cu = {c.uid for c in comps if like(c)}
        size = render(ms, comps, lambda c: hue(c.uid, 0.5 + 0.45 * ((c.uid * 0.37) % 1)) if c.uid in cu else None, '%s_%s.png' % (opt['out'], name), views, px, box,
                      {u: str(u) for u in cu})
        print('  图 %s_%s.png %s（%d 个候选）' % (opt['out'], name, size, len(cu)))


def preview(key, opt):
    J, BIN, ms, comps = load(key)
    bricks = select(key, comps, ms)
    tur = turpiv(key)
    owner, isx = {}, set()
    for i, b in enumerate(bricks):
        for c in b['core']:
            owner[c.uid] = i
        for c in b['extra']:
            owner[c.uid] = i
            isx.add(c.uid)
    zs, gs = {}, {}
    for b in bricks:
        zs[b['z']] = zs.get(b['z'], 0) + 1
        gs[b['eg']] = gs.get(b['eg'], 0) + 1
    print('%s：%d 块（%s）；组：%s' % (key, len(bricks), '、'.join('%s %d' % kv for kv in sorted(zs.items())), '、'.join('%s %d' % kv for kv in sorted(gs.items()))))
    if opt.get('list') == '1':
        for b in bricks:
            g = geometry(b, ms, tur)
            print('  #%-3d %s %-5s %-6s c=(%6.2f %5.2f %6.2f) n=(%5.2f %5.2f %5.2f) %.2f×%.2f×%.2f 块 %s 跟着 %d' % (
                b['k'], b['z'], b['eg'], b['g'], *g['c'], *g['n'], g['w'], g['h'], g['t'], ','.join(str(c.uid) for c in b['core'][:5]), len(b['extra'])))
    box = [float(x) for x in opt['box'].split(',')] if 'box' in opt else None
    if 'out' in opt:
        main = {max(b['core'], key=lambda c: c.area).uid: str(b['k']) for b in bricks}

        def col(c):
            if c.uid not in owner:
                return None
            r, g, bl = hue(owner[c.uid])
            return (r * 0.55 + 110, g * 0.55 + 110, bl * 0.55 + 110) if c.uid in isx else (r, g, bl)
        size = render(ms, comps, col, opt['out'] + '.png', opt.get('views', 'top,side,front').split(','), float(opt.get('px', 60)), box,
                      main if opt.get('label', '1') == '1' else None)
        print('  图', opt['out'] + '.png', size)
    return bricks


def backing(b, g, soup):
    """这块砖后面贴着的车体表面离它里面那一面多远（格）：从砖外面顺着法线往里打 5 根射线（中心 + 四个偏一点的），
       打到的面和砖平行（法线夹角 20° 以内）、五根里至少四根深浅差不过 0.12 格才算——返回中位数；不然 -1（后面是空的、是斜的或者弯的：炸掉以后不贴熏黑的底板）"""
    A, B, C = soup
    if len(A) == 0:
        return -1.0
    n, u = g['n'], g['u']
    v = np.cross(n, u)
    cen = g['c'] + n * g['t']                       # 砖外面那一面的中心
    near = np.linalg.norm((A + B + C) / 3 - cen, axis=1) < max(g['w'], g['h']) * 0.8 + g['t'] + 2.5
    A, B, C = A[near], B[near], C[near]
    if len(A) == 0:
        return -1.0
    e1, e2 = B - A, C - A
    tn = np.cross(e1, e2)
    tn /= np.maximum(np.linalg.norm(tn, axis=1, keepdims=True), 1e-12)
    d = -n
    pv = np.cross(d, e2)
    det = (e1 * pv).sum(1)
    ok = np.abs(det) > 1e-10
    inv = np.where(ok, 1 / np.where(ok, det, 1), 0)
    out = []
    for a, bb in ((0, 0), (0.3, 0.3), (-0.3, 0.3), (0.3, -0.3), (-0.3, -0.3)):
        o = cen + u * (a * g['w'] / 2) + v * (bb * g['h'] / 2) + n * 0.05
        sv = o - A
        uu = (sv * pv).sum(1) * inv
        q = np.cross(sv, e1)
        vv = (q * d).sum(1) * inv
        t = (q * e2).sum(1) * inv
        hit = ok & (uu >= -1e-6) & (vv >= -1e-6) & (uu + vv <= 1 + 1e-6) & (t > 1e-4) & (t < g['t'] + 0.05 + 0.75)
        if not hit.any():
            continue
        j = np.nonzero(hit)[0][np.argmin(t[hit])]
        if abs(float(tn[j] @ n)) < 0.94:
            continue
        out.append(float(t[j]) - 0.05 - g['t'])
    if len(out) < 4 or max(out) - min(out) > 0.12:
        return -1.0
    return round(max(0.0, float(np.median(out))), 3)


def lua(v):
    if isinstance(v, dict):
        return '{ ' + ', '.join('%s = %s' % (k, lua(v[k])) for k in sorted(v)) + ' }'
    if isinstance(v, (list, tuple)):
        return '{ ' + ', '.join(lua(x) for x in v) + ' }'
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, str):
        return json.dumps(v, ensure_ascii=False)
    if isinstance(v, float):
        return ('%.3f' % v).rstrip('0').rstrip('.')
    return str(v)


def compact(J, BIN):
    """只留场景里用到的节点、网格、访问器、缓冲视图（材质、贴图、图片全留）；重排二进制块"""
    used = []

    def walk(i):
        if i in used:
            return
        used.append(i)
        for c in J['nodes'][i].get('children', []):
            walk(c)
    for sc in J['scenes']:
        for i in sc['nodes']:
            walk(i)
    used.sort()
    nmap = {o: k for k, o in enumerate(used)}
    nodes = [J['nodes'][i] for i in used]
    for n in nodes:
        if 'children' in n:
            n['children'] = [nmap[c] for c in n['children']]
    for sc in J['scenes']:
        sc['nodes'] = [nmap[i] for i in sc['nodes']]
    mused = sorted({n['mesh'] for n in nodes if 'mesh' in n})
    mmap = {o: k for k, o in enumerate(mused)}
    meshes = [J['meshes'][i] for i in mused]
    for n in nodes:
        if 'mesh' in n:
            n['mesh'] = mmap[n['mesh']]
    aused = set()
    for m in meshes:
        for pr in m['primitives']:
            aused.update(pr['attributes'].values())
            if 'indices' in pr:
                aused.add(pr['indices'])
    aused = sorted(aused)
    amap = {o: k for k, o in enumerate(aused)}
    accs = [J['accessors'][i] for i in aused]
    for m in meshes:
        for pr in m['primitives']:
            pr['attributes'] = {k: amap[v] for k, v in pr['attributes'].items()}
            if 'indices' in pr:
                pr['indices'] = amap[pr['indices']]
    bused = sorted({a['bufferView'] for a in accs if 'bufferView' in a} | {im['bufferView'] for im in J.get('images', []) if 'bufferView' in im})
    bmap = {o: k for k, o in enumerate(bused)}
    out = bytearray()
    views = []
    for i in bused:
        bv = dict(J['bufferViews'][i])
        while len(out) % 4:
            out.append(0)
        off = bv.get('byteOffset', 0)
        data = BIN[off:off + bv['byteLength']]
        bv['byteOffset'] = len(out)
        out.extend(data)
        views.append(bv)
    for a in accs:
        if 'bufferView' in a:
            a['bufferView'] = bmap[a['bufferView']]
    for im in J.get('images', []):
        if 'bufferView' in im:
            im['bufferView'] = bmap[im['bufferView']]
    J['nodes'], J['meshes'], J['accessors'], J['bufferViews'] = nodes, meshes, accs, views
    return J, out


def write(key, opt):
    sp = SPEC[key]
    J, BIN, ms, comps = load(key)
    BIN = bytearray(BIN)
    bricks = select(key, comps, ms)
    tur = turpiv(key)
    imgs = glbio.images(J, BIN)
    # 每块网格：三角形归哪块砖（-1 留在原处）、原始的顶点属性（位置换成车的坐标）
    own, raw, tcol = {}, {}, {}
    for bi, b in enumerate(bricks):
        for c in b['core'] + b['extra']:
            a = own.setdefault(c.mi, np.full(len(ms[c.mi].idx), -1))
            a[c.tris] = bi
    for mi in own:
        m = ms[mi]
        pr = J['meshes'][m.mi]['primitives'][m.pi]
        d = {}
        for name, ai in pr['attributes'].items():
            d[name] = m.P if name == 'POSITION' else (m.N if name == 'NORMAL' and m.N is not None else glbio.accessor(J, BIN, ai).astype(np.float64))
        raw[mi] = d
        col, _ = glbio.tri_colors(J, imgs, m)
        tcol[mi] = np.clip(col, 0, 1) ** (1 / 2.2) * 255

    def add_node(name, pieces):
        """pieces：[(网格号, 三角形号数组)]，同一种材质、同一套顶点属性——拼成一个节点；返回 (中心, 大小, 三角形数)"""
        keys = sorted(raw[pieces[0][0]].keys())
        cols = {k: [] for k in keys}
        idxs, base = [], 0
        for mi, ti in pieces:
            m = ms[mi]
            tri = m.idx[ti]
            used = np.unique(tri.reshape(-1))
            remap = np.full(len(m.P), -1, np.int64)
            remap[used] = np.arange(len(used))
            idxs.append(remap[tri] + base)
            base += len(used)
            for k in keys:
                cols[k].append(raw[mi][k][used])
        pos = np.concatenate(cols['POSITION'])
        lo, hi = pos.min(axis=0), pos.max(axis=0)
        ctr = (lo + hi) / 2
        acc = {}
        for k in keys:
            arr = np.concatenate(cols[k])
            if k == 'POSITION':
                arr = arr - ctr
            arr = np.ascontiguousarray(arr, dtype=np.float32)
            while len(BIN) % 4:
                BIN.append(0)
            J['bufferViews'].append({'buffer': 0, 'byteOffset': len(BIN), 'byteLength': arr.nbytes, 'target': 34962})
            BIN.extend(arr.tobytes())
            ad = {'bufferView': len(J['bufferViews']) - 1, 'componentType': 5126, 'count': int(arr.shape[0]), 'type': {2: 'VEC2', 3: 'VEC3', 4: 'VEC4'}[arr.shape[1]]}
            if k == 'POSITION':
                ad['min'] = [float(x) for x in arr.min(axis=0)]
                ad['max'] = [float(x) for x in arr.max(axis=0)]
            J['accessors'].append(ad)
            acc[k] = len(J['accessors']) - 1
        ind = np.ascontiguousarray(np.concatenate(idxs).reshape(-1), dtype=np.uint32)
        while len(BIN) % 4:
            BIN.append(0)
        J['bufferViews'].append({'buffer': 0, 'byteOffset': len(BIN), 'byteLength': ind.nbytes, 'target': 34963})
        BIN.extend(ind.tobytes())
        J['accessors'].append({'bufferView': len(J['bufferViews']) - 1, 'componentType': 5125, 'count': int(len(ind)), 'type': 'SCALAR'})
        prim = {'attributes': acc, 'indices': len(J['accessors']) - 1, 'mode': 4}
        mat = ms[pieces[0][0]].mat
        if mat is not None:
            prim['material'] = mat
        J['meshes'].append({'name': name, 'primitives': [prim]})
        J['nodes'].append({'name': 'V_%s__%s' % (key, name), 'mesh': len(J['meshes']) - 1, 'translation': [float(x) for x in ctr]})
        new_nodes.append(len(J['nodes']) - 1)
        return [round(float(x), 3) for x in ctr], [round(float(x), 3) for x in (hi - lo)], int(len(ind) // 3)

    def by_material(items):
        """[(网格号, 三角形号)] 按（材质, 属性集）分堆，面积大的在前"""
        d = {}
        for mi, ti in items:
            k = (ms[mi].mat, tuple(sorted(raw[mi].keys())))
            d.setdefault(k, []).append((mi, ti))

        def area(pl):
            tot = 0.0
            for mi, ti in pl:
                T = ms[mi].P[ms[mi].idx[ti]]
                tot += float(np.linalg.norm(np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]), axis=1).sum())
            return tot
        return sorted(d.values(), key=lambda pl: -area(pl))

    # 没被切走的车体 / 炮塔三角形（砖后面贴着什么面：backing 用）
    soup = {}
    for gname in ('Body', 'Turret'):
        As, Bs, Cs = [], [], []
        for mi, m in enumerate(ms):
            pn = glbio.part_name(m.node)
            if not pn.startswith(gname) or len(m.idx) == 0:
                continue
            keep = own[mi] < 0 if mi in own else np.ones(len(m.idx), bool)
            T = m.P[m.idx[keep]]
            As.append(T[:, 0]); Bs.append(T[:, 1]); Cs.append(T[:, 2])
        soup[gname] = (np.concatenate(As), np.concatenate(Bs), np.concatenate(Cs)) if As else (np.zeros((0, 3)),) * 3
    old = old_meta(key)
    new_nodes, meta, out = [], {}, []
    src_parts = {}   # 每一组用到了哪些原块（rep）
    # 一块块砖
    for b in bricks:
        g = geometry(b, ms, tur)
        items = {}
        for c in b['core'] + b['extra']:
            items.setdefault(c.mi, []).append(c.tris)
        items = [(mi, np.concatenate(tl)) for mi, tl in items.items()]
        gname = 'Turret' if b['g'] == 'Turret' else 'Body'
        names = []
        for j, pl in enumerate(by_material(items)):
            name = '%s_E%d%s' % (gname, b['k'], '' if j == 0 else chr(ord('a') + j))
            c_, s_, n_ = add_node(name, pl)
            meta[name] = {'g': gname, 'c': c_, 's': s_, 'k': 'era', 'ek': b['k'], 'eg': b['eg']}
            names.append(name)
        main = max(b['core'], key=lambda c: c.area)
        col = tcol[main.mi][main.tris].mean(axis=0)
        for c in b['core'] + b['extra']:
            src_parts.setdefault(b['eg'], set()).add(c.part)
        bk = -1.0 if b['open'] else backing(b, g, soup[gname])
        out.append({'k': b['k'], 'z': b['z'], 'g': 't' if gname == 'Turret' else 'h', 'eg': b['eg'], 'open': bool(b['open']), 'bk': bk,
                    'c': [round(float(x), 3) for x in g['c']], 'n': [round(float(x), 4) for x in g['n']], 'u': [round(float(x), 4) for x in g['u']],
                    'w': round(g['w'], 3), 'h': round(g['h'], 3), 't': round(g['t'], 3), 'col': [int(round(x)) for x in col], 'parts': names})
    # 同一组的合成一块（平时画的）
    groups = {}
    for b in bricks:
        groups.setdefault(b['eg'], []).append(b)
    gparts = {}
    for gid in sorted(groups):
        items = {}
        for b in groups[gid]:
            for c in b['core'] + b['extra']:
                items.setdefault(c.mi, []).append(c.tris)
        items = [(mi, np.concatenate(tl)) for mi, tl in items.items()]
        gname = 'Turret' if groups[gid][0]['g'] == 'Turret' else 'Body'
        for j, pl in enumerate(by_material(items)):
            name = '%s_G%s%s' % (gname, gid, '' if j == 0 else chr(ord('a') + j))
            c_, s_, n_ = add_node(name, pl)
            meta[name] = {'g': gname, 'c': c_, 's': s_, 'k': 'erag', 'eg': gid, 'rep': sorted(src_parts[gid])}
            if all(b['open'] for b in groups[gid]):
                meta[name]['eo'] = True   # 这一组是侧裙板本身（后面是空的）：真车没有爆反的同模型型号也照画（不然裙板缺一截）
            gparts.setdefault(gid, []).append(name)
    # 被切过的原块：剩下的三角形换个名字（rep 顶替原块）
    gone = []
    for mi, a in own.items():
        m = ms[mi]
        pn = glbio.part_name(m.node)
        rest = np.nonzero(a < 0)[0]
        gone.append(m.ni)
        if len(rest) == 0:
            print('  %s 整块都是爆反，不留剩余块' % pn)
            continue
        name = pn + 'x'
        c_, s_, n_ = add_node(name, [(mi, rest)])
        e = {k: v for k, v in old.get(pn, {}).items() if k not in ('c', 's', 'rep', 'c0', 's0')}
        e.update({'c': c_, 's': s_, 'rep': [pn] + [r for r in old.get(pn, {}).get('rep', []) if r != pn]})
        e.setdefault('g', 'Turret' if pn.startswith('Turret') else 'Body')
        meta[name] = e
        print('  %-10s → %-11s 留 %d / %d 个三角形（切走 %d）' % (pn, name, len(rest), len(a), len(a) - len(rest)))
    # 场景：旧节点拿掉，新节点接在场景根上（坐标已经是车的坐标）
    for sc in J['scenes']:
        sc['nodes'] = [i for i in sc['nodes'] if i not in gone] + new_nodes
    for n in J['nodes']:
        if 'children' in n:
            n['children'] = [i for i in n['children'] if i not in gone]
    J, BIN2 = compact(J, BIN)
    dst = opt.get('to') or os.path.join(ROOT, 'models', 'veh', key + '.glb')
    size = glbio.write_glb(dst, J, BIN2)
    print('写好了 %s（%.1f MB）：%d 块砖、%d 组、新节点 %d 个' % (os.path.relpath(dst, ROOT) if dst.startswith(ROOT) else dst, size / 1e6, len(bricks), len(groups), len(new_nodes)))
    if opt.get('to'):
        return
    write_meta(key, meta)
    allb = json.load(open(BRICKS, encoding='utf-8')) if os.path.exists(BRICKS) else {}
    allb[key] = {'orig': sp['orig'], 'bricks': out, 'groups': gparts}
    json.dump(allb, open(BRICKS, 'w', encoding='utf-8'), ensure_ascii=False, indent=None, separators=(',', ':'), sort_keys=True)
    open(BRICKS, 'a', encoding='utf-8').write('\n')
    print('写好了 %s：%s %d 块' % (os.path.relpath(BRICKS, ROOT), key, len(out)))


GEN = r'(?:Body|Turret)_(?:\d+x|E\d+[a-z]?|G\w+)'
ENTRY = r' = \{ [^{}]*(?:\{[^{}]*\}[^{}]*)*\}, '


def old_meta(key):
    """ImportedMeta 里这个模型现有的块：{ 名字: { 字段 } }（只取 erasplit 用得着的简单字段）"""
    txt = open(META, encoding='utf-8').read()
    i = txt.find('\n    %s = { ' % key)
    line = txt[i + 1:txt.find('\n', i + 1)]
    out = {}
    j = line.find('parts = { ') + len('parts = { ')
    for m in re.finditer(r'(\w+)' + ENTRY, line[j:]):
        name = m.group(1)
        body = m.group(0)
        e = {}
        mm = re.search(r'[ {]g = "(\w+)"', body)
        if mm:
            e['g'] = mm.group(1)
        mm = re.search(r'[ {]k = "(\w+)"', body)
        if mm:
            e['k'] = mm.group(1)
        mm = re.search(r'[ {]col = \{ (\d+), (\d+), (\d+) \}', body)
        if mm:
            e['col'] = [int(mm.group(1)), int(mm.group(2)), int(mm.group(3))]
        mm = re.search(r'[ {]rep = \{ ([^}]*) \}', body)
        if mm:
            e['rep'] = re.findall(r'"(\w+)"', mm.group(1))
        for fld in ('a',):
            mm = re.search(r'[ {]%s = ([\d.]+)' % fld, body)
            if mm:
                e[fld] = float(mm.group(1))
        for fld in ('met',):
            if re.search(r'[ {]%s = true' % fld, body):
                e[fld] = True
        mm = re.search(r'[ {]m = "(\w+)"', body)
        if mm:
            e['m'] = mm.group(1)
        out[name] = e
    return out


def write_meta(key, meta):
    """ImportedMeta 里这个模型那一行：先去掉上次切出来的（…x、…_E…、…_G…），再把新块加在 parts 最前面；原块的元数据留着（没重新导入的照旧用原块）"""
    lines = open(META, encoding='utf-8').read().split('\n')
    tag = '    %s = { ' % key
    k = next((i for i, ln in enumerate(lines) if ln.startswith(tag)), None)
    assert k is not None, 'ImportedMeta 里没有 %s' % key
    ln = lines[k]
    j = ln.find('parts = { ') + len('parts = { ')
    head, tail = ln[:j], ln[j:]
    tail = re.sub(GEN + ENTRY, '', tail)
    add = ''.join('%s = %s, ' % (name, lua(meta[name])) for name in sorted(meta))
    lines[k] = head + add + tail
    open(META, 'w', encoding='utf-8').write('\n'.join(lines))
    print('写好了 %s：%s 加了 %d 块' % (os.path.relpath(META, ROOT), key, len(meta)))


if __name__ == '__main__':
    args = [a for a in sys.argv[1:] if '=' not in a]
    opt = dict(a.split('=', 1) for a in sys.argv[1:] if '=' in a)
    if len(args) < 2:
        print(__doc__ or '用法见文件开头')
        sys.exit(1)
    key, cmd = args[0], args[1]
    if cmd == 'scan':
        SPEC.setdefault(key, {})
        scan(key, opt)
    elif cmd == 'zones':
        SPEC.setdefault(key, {})
        zones(key, opt)
    elif cmd == 'preview':
        preview(key, opt)
    elif cmd == 'write':
        write(key, opt)
