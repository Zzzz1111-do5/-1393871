# 《雾冠河谷》（Mistfall）：把 codex 做的 Roblox 雨林工程接进全面大战场要的数据都从这里出。
#   codex 12-21 在分支 claude/keen-heisenberg-6zzaoc 上提交了 maps/Mistfall/Mistfall_Rainforest.zip（里面一个 38.7 MB 的 .rbxlx）：
#   一条河从北边的瀑布往南流进海的雨林河谷，自带「坦克对直升机」的小玩法。这里只读它的数据，不执行它里面的任何脚本。
#
#   python3 -I tools/mistfall/mist_place.py fetch <分支或提交> <目录>        取回 zip、校验、解出 .rbxlx
#   python3 -I tools/mistfall/mist_place.py data <目录> <仓库根目录>          出数据模块（src/ReplicatedStorage/MistfallH / Mat / Meta）、
#                                                                             测试用的参考点（tools/mock/mistfall_ref.lua）、
#                                                                             写进地点文件的地形（<目录>/SmoothGrid.game.bin）
#   python3 -I tools/mistfall/mist_place.py verify <目录>                     核对地形格式：照高度表重新生成，要和 codex 文件里的一个字节不差
#   python3 -I tools/mistfall/mist_place.py check <地点文件.rbxl> <目录> <pylib>  出好的地点文件（tools/build.luau map=mistfall codex=<目录>，
#                                                                             压没压过都行）用另一套解析器读回来对一遍；<pylib> 里要有 lz4、zstandard
#
#   坐标：codex 的工程水面在 y = 20，游戏里水面一律在 y = 0——整张图往下挪 20 格（零件在 tools/build.luau 里挪，地形在这里重写）；
#   东西、南北不动，比例不动（它的坦克 6.8 格高，和游戏的 1 米 = 2.8 格对得上）。
#   高度表：832 × 704 格、4 格一格，盖 x −1664…1664、z −1408…1408；格子的数是那一列体素顶的高（格的 1/8）。
import sys, os, re, io, json, math, hashlib, zipfile, subprocess, base64, collections
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

ZIP_PATH = 'maps/Mistfall/Mistfall_Rainforest.zip'
ZIP_SHA256 = '1a76e8ffb60ad8bdff7d471fad989e54dd4d00893e54d1e2271140fc5154adb3'
PLACE = 'Mistfall_Rainforest.rbxlx'
W, H, CELL, X0, Z0 = 832, 704, 4, -1664, -1408
LIFT = 20.0            # codex 的水面高；游戏里的高 = 它的高 − LIFT
SEA_FLOOR = -17.0      # 表外面接到的海底（游戏的高；codex 的海底是 3 格）
FALL = 560.0           # 表外面多远接到海底
PAD = 1024             # 写进地点文件的地形：1024 × 1024 格（±2048 格）
NAMES = ["Air", "Water", "Grass", "Slate", "Concrete", "Brick", "Sand", "WoodPlanks", "Rock", "Glacier", "Snow", "Sandstone",
         "Mud", "Basalt", "Ground", "CrackedLava", "Asphalt", "Cobblestone", "Ice", "LeafyGrass", "Salt", "Limestone", "Pavement"]
MATS = ["Sand", "Rock", "Grass", "Slate", "Limestone", "LeafyGrass", "Ground", "Mud"]   # 这张图用到的八种（MistfallMat 里的序号 0～7）
ALPHA = ''.join(chr(c) for c in range(33, 127) if c not in (34, 92))                    # 92 个字符（同 VermilionTerrain 的 DEC）
assert len(ALPHA) == 92

def fetch(ref, outdir):
    os.makedirs(outdir, exist_ok=True)
    data = subprocess.run(['git', 'show', '%s:%s' % (ref, ZIP_PATH)], check=True, capture_output=True).stdout
    h = hashlib.sha256(data).hexdigest()
    if h != ZIP_SHA256:
        raise SystemExit('SHA-256 对不上：%s（记着的是 %s）——codex 换了新版的话先看看改了什么' % (h, ZIP_SHA256))
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        infos = [i for i in z.infolist() if not i.is_dir()]
        if len(infos) != 1 or os.path.basename(infos[0].filename) != PLACE:
            raise SystemExit('zip 里不是那一个文件：%s' % [i.filename for i in infos])
        body = z.read(infos[0])
    open(os.path.join(outdir, PLACE), 'wb').write(body)
    print('取回 %s：%d 字节（zip %d 字节，SHA-256 对得上）' % (PLACE, len(body), len(data)))

# ---------------------------------------------------------------- 读 .rbxlx
def _props(item):
    pr = item.find('Properties'); d = {}
    if pr is not None:
        for c in pr: d[c.get('name')] = c
    return d
def _txt(e): return (e.text or '') if e is not None else ''
def _name(item): return _txt(_props(item).get('Name'))
def _vec(e): return [float(e.find(k).text) for k in ('X', 'Y', 'Z')]

def load(d):
    import numpy as np
    root = ET.parse(os.path.join(d, PLACE)).getroot()
    R = {}
    # 高度表
    land = rules = ter = None
    for it in root.iter('Item'):
        c = it.get('class')
        if c == 'ModuleScript' and _name(it) == 'Land': land = it
        elif c == 'ModuleScript' and _name(it) == 'Rules': rules = it
        elif c == 'Terrain': ter = it
    strips = {}
    for k in land.findall('Item'):
        n = _name(k)
        if n.startswith('Strip'): strips[int(n[5:])] = _txt(_props(k)['Value'])
    data = ''.join(strips[i] for i in range(1, len(strips) + 1))
    assert len(data) == W * H * 3, '高度表不是 832 × 704'
    alphabet = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+-"
    dig = np.full(256, -1, dtype=np.int32)
    for i, ch in enumerate(alphabet): dig[ord(ch)] = i
    b = np.frombuffer(data.encode('ascii'), dtype=np.uint8).reshape(H, W, 3)
    assert (dig[b] >= 0).all()
    R['hq'] = (dig[b[:, :, 0]] * 64 + dig[b[:, :, 1]]).astype(np.int32)       # [z][x]，格的 1/8（codex 的高）
    R['mat'] = dig[b[:, :, 2]].astype(np.uint8)                              # 引擎里的材质号
    R['rules'] = _txt(_props(rules)['Source'])
    for pr in ter.find('Properties'):
        if pr.get('name') == 'SmoothGrid':
            R['grid'] = base64.b64decode(''.join((pr.text or '').split()))
    # 零件
    ws = [t for t in root.findall('Item') if t.get('class') == 'Workspace'][0]
    rf = [k for k in ws.findall('Item') if _name(k) == 'Rainforest'][0]
    parts = []
    def walk(item, cat, cell):
        for k in item.findall('Item'):
            c = k.get('class')
            if c == 'Part':
                p = _props(k)
                cf = p['CFrame']
                size = _vec(p['size'] if 'size' in p else p['Size'])
                shp = _txt(p.get('shape') if 'shape' in p else p.get('Shape'))
                parts.append({'cat': cat, 'cell': cell, 'name': _name(k), 'pos': _vec(cf),
                              'rot': [float(cf.find(a).text) for a in ('R00', 'R01', 'R02', 'R10', 'R11', 'R12', 'R20', 'R21', 'R22')],
                              'size': size, 'shape': int(shp or 1), 'collide': _txt(p.get('CanCollide')) == 'true',
                              'mat': int(_txt(p.get('Material')) or 0)})
            else:
                walk(k, cat, cell or (_name(k) if c == 'Model' else ''))
    for catf in rf.findall('Item'): walk(catf, _name(catf), '')
    R['parts'] = parts
    return R

# ---------------------------------------------------------------- 地形函数（和 src/ReplicatedStorage/MistfallTerrain.lua 一模一样）
def smooth01(t):
    t = 0.0 if t < 0 else (1.0 if t > 1 else t)
    return t * t * (3 - 2 * t)

def height_fn(hq):
    """游戏的高（水面 0）。表里按格子中心双线性插值；表外面：最近的边上的高，往外 FALL 格平滑接到海底"""
    def f(x, z):
        u, v = (x - X0 - CELL / 2) / CELL, (z - Z0 - CELL / 2) / CELL
        uc = min(max(u, 0.0), W - 1.0); vc = min(max(v, 0.0), H - 1.0)
        ix = min(int(math.floor(uc)), W - 2); iz = min(int(math.floor(vc)), H - 2)
        tx, tz = uc - ix, vc - iz
        a = hq[iz][ix] + (hq[iz][ix + 1] - hq[iz][ix]) * tx
        b = hq[iz + 1][ix] + (hq[iz + 1][ix + 1] - hq[iz + 1][ix]) * tx
        h = (a + (b - a) * tz) / 8.0 - LIFT
        if u != uc or v != vc:
            dx, dz = (u - uc) * CELL, (v - vc) * CELL
            k = smooth01(math.sqrt(dx * dx + dz * dz) / FALL)
            h = h + (SEA_FLOOR - h) * k
        return h
    return f

def parse_rules(src):
    def block(name):
        i = src.index(name + '={')
        j = i + len(name) + 1
        depth, k = 0, j
        while True:
            ch = src[k]
            if ch == '{': depth += 1
            elif ch == '}':
                depth -= 1
                if depth == 0: break
            k += 1
        return src[j:k + 1]
    num = r'(-?[\d.]+)'
    sectors = [(m.group(1), m.group(2), float(m.group(3)), float(m.group(4)), float(m.group(5)))
               for m in re.finditer(r'\{"(\w)","([^"]+)",V\(%s,%s,%s\)\}' % (num, num, num), block('Sectors'))]
    def lines(name):
        out = []
        for ln in re.findall(r'\{((?:V\([^)]*\),?)+)\}', block(name)):
            out.append([(float(a), float(b), float(c)) for a, b, c in re.findall(r'V\(%s,%s,%s\)' % (num, num, num), ln)])
        return out
    river = [(float(a), float(b), float(c)) for a, b, c in re.findall(r'\{%s,%s,%s\}' % (num, num, num), block('River'))]
    bounds = re.search(r'Bounds=Vector2\.new\(%s,%s\)' % (num, num), src)
    return {'sectors': sectors, 'roads': lines('Roads'), 'links': lines('Links'), 'river': river,
            'bounds': (float(bounds.group(1)), float(bounds.group(2))), 'ceiling': float(re.search(r'Ceiling=%s' % num, src).group(1))}

def orient(r):
    """旋转矩阵（行排）→ CFrame.fromOrientation(rx, ry, rz) 的三个角（R = Ry · Rx · Rz）"""
    sx = -r[5]
    sx = max(-1.0, min(1.0, sx))
    rx = math.asin(sx)
    if abs(sx) > 0.99999:        # 正好竖着：ry、rz 分不开，全算在 ry 上
        return rx, math.atan2(-r[6], r[0]), 0.0
    return rx, math.atan2(r[2], r[8]), math.atan2(r[3], r[4])

def from_orient(rx, ry, rz):
    cx, sx, cy, sy, cz, sz = math.cos(rx), math.sin(rx), math.cos(ry), math.sin(ry), math.cos(rz), math.sin(rz)
    return [cy * cz + sy * sx * sz, -cy * sz + sy * sx * cz, sy * cx, cx * sz, cx * cz, -sx, -sy * cz + cy * sx * sz, sy * sz + cy * sx * cz, cy * cx]

# 哪些零件是挡东西的：{ (类, 名字): 种 }。1 石头、2 大树的树干、3 小树、4 椰树、5 瀑布边的石柱
#   3、4 是撞得倒、打得断的树（TREE_TRUNK）：不摆碰撞体，归游戏的 Trees.lua 管，另出一张表（trees）
KIND = {('Limestone', 'Stone'): 1, ('Rainforest', 'Ironwood'): 2, ('Understorey', 'Sapling'): 3,
        ('Coconut palms', 'Palm bole'): 4, ('Coconut palms', 'Palm stem'): 4, ('Falls', 'Pillar'): 5}
TREE_TRUNK = {('Understorey', 'Sapling'): 3, ('Coconut palms', 'Palm bole'): 4}
# 挡视线不挡车的大灌木（电脑的视线问 Map.lineClear）：圆球网格的零件，按占地的圆 + 上下半高记
SOFT = {('Brush', 'Thicket'), ('Uplands', 'Scrub'), ('Grove', 'Shrub')}

def cyl_ends(p):
    """圆柱零件（轴是自己的 X）的两头：返回（低的一头, 高的一头）"""
    ax = (p['rot'][0], p['rot'][3], p['rot'][6])
    L = p['size'][0] / 2.0
    a = [p['pos'][i] - ax[i] * L for i in range(3)]
    b = [p['pos'][i] + ax[i] * L for i in range(3)]
    return (a, b) if a[1] <= b[1] else (b, a)

def tree_groups(parts):
    """撞得倒的树：一格里零件的顺序是「树干、这棵的枝叶……、下一棵的树干……」，照这个顺序一棵一组。
    返回 [{kind, base 树根（codex 的坐标）, r 树干半径, h 树高, n 零件数, reach 枝叶离树根最远（水平）, trunk 树干零件}]"""
    out, cur = [], None
    where = None
    for p in parts:
        key = (p['cat'], p['cell'])
        k = TREE_TRUNK.get((p['cat'], p['name']))
        if k:
            lo, hi = cyl_ends(p)
            cur = {'kind': k, 'base': lo, 'top': hi[1], 'r': max(p['size'][1], p['size'][2]) / 2.0, 'n': 0, 'reach': 0.0, 'trunk': p}
            out.append(cur)
            where = key
        elif key != where:
            cur = None
        if cur is not None:
            cur['n'] += 1
            cur['top'] = max(cur['top'], p['pos'][1] + min(p['size']) / 2.0)
            cur['reach'] = max(cur['reach'], math.hypot(p['pos'][0] - cur['base'][0], p['pos'][2] - cur['base'][2]))
    for t in out: t['h'] = t['top'] - t['base'][1]
    return out

def enc2(v):
    assert 0 <= v < 8464, v
    return ALPHA[v // 92] + ALPHA[v % 92]

def lua_num(v, nd=2):
    s = ('%.' + str(nd) + 'f') % v
    if '.' in s: s = s.rstrip('0').rstrip('.')
    return '0' if s in ('-0', '') else s

def data(d, repo):
    import numpy as np
    import smoothgrid as SG
    R = load(d)
    hq, mat = R['hq'], R['mat']
    rs = os.path.join(repo, 'src', 'ReplicatedStorage')
    # ---- 高度
    rows = [''.join(enc2(int(v)) for v in hq[j]) for j in range(H)]
    with open(os.path.join(rs, 'MistfallH.lua'), 'w', encoding='utf-8') as f:
        f.write('-- 《雾冠河谷》的高度表（tools/mistfall/mist_place.py data 生成，别手改）：%d 行（从北往南）× %d 列（从西往东），4 格一格；\n' % (H, W))
        f.write('--   每格两个字符（92 进制，同 VermilionTerrain 的 DEC）= codex 的工程里这一列体素顶的高 × 8（它的水面在 20 格：游戏里的高 = 数 / 8 − 20）\n')
        f.write('return {\n')
        for r in rows: f.write('"%s",\n' % r)
        f.write('}\n')
    # ---- 材质
    mi = np.full(256, -1, dtype=np.int32)
    for k, n in enumerate(MATS): mi[NAMES.index(n)] = k
    mm = mi[mat]
    assert (mm >= 0).all(), '有没见过的材质'
    with open(os.path.join(rs, 'MistfallMat.lua'), 'w', encoding='utf-8') as f:
        f.write('-- 《雾冠河谷》的地表材质（mist_place.py data 生成）：%d 行，每行一段一段存——两个字符 = （连着几格 − 1）× 8 + 材质序号；\n' % H)
        f.write('--   序号 0～7：%s\n' % '、'.join(MATS))
        f.write('return {\n')
        for j in range(H):
            row = mm[j]; out = []; i = 0
            while i < W:
                k = i
                while k + 1 < W and row[k + 1] == row[i] and k + 1 - i < 1057: k += 1
                out.append(enc2((k - i) * 8 + int(row[i])))
                i = k + 1
            f.write('"%s",\n' % ''.join(out))
        f.write('}\n')
    # ---- 路、据点、河、挡东西的零件
    RU = parse_rules(R['rules'])
    hf = height_fn(hq)
    cols, kinds = [], collections.Counter()
    worst = 0.0
    n_known = 0
    for p in R['parts']:
        k = KIND.get((p['cat'], p['name']))
        if not k or not p['collide']: continue
        n_known += 1
        if k == 3 or k == 4: continue          # 撞得倒的树：不摆碰撞体（下面的 trees）
        rx, ry, rz = orient(p['rot'])
        back = from_orient(rx, ry, rz)
        worst = max(worst, max(abs(a - b) for a, b in zip(back, p['rot'])))
        cols.append((k, p['pos'][0], p['pos'][1] - LIFT, p['pos'][2], p['size'][0], p['size'][1], p['size'][2], rx, ry, rz, p['shape']))
        kinds[k] += 1
    assert worst < 2e-4, '朝向换算差太多：%g' % worst
    total_coll = sum(1 for p in R['parts'] if p['collide'])
    assert total_coll == n_known, 'codex 标了碰撞的零件有 %d 个，认出来 %d 个——有新的种类' % (total_coll, n_known)
    # 撞得倒的树
    groups = tree_groups(R['parts'])
    trees, tkinds = [], collections.Counter()
    for t in groups:
        assert t['trunk']['shape'] == 2, '树干不是圆柱'
        assert 0.3 < t['r'] < 2.0 and 8 < t['h'] < 90, '树的尺寸不对：%r' % (t,)
        assert t['reach'] < (30 if t['kind'] == 3 else 45), '有一棵树的枝叶离树根 %.1f 格——分组分错了' % t['reach']
        trees.append((t['kind'], t['base'][0], t['base'][1] - LIFT, t['base'][2], t['r'], t['h']))
        tkinds[t['kind']] += 1
    # 挡视线的大灌木：水平半径 4 格以上的
    soft = []
    for p in R['parts']:
        if (p['cat'], p['name']) in SOFT:
            rh = (p['size'][0] + p['size'][2]) / 4.0
            if rh >= 4.0: soft.append((p['pos'][0], p['pos'][1] - LIFT, p['pos'][2], rh, p['size'][1] / 2.0))
    falls = []
    for p in R['parts']:
        if p['cat'] == 'Falls' and p['name'] == 'Plunge':
            falls.append((p['pos'][0], p['pos'][1] - LIFT, p['pos'][2]))
    with open(os.path.join(rs, 'MistfallMeta.lua'), 'w', encoding='utf-8') as f:
        f.write('-- 《雾冠河谷》：codex 的工程里量出来的东西（mist_place.py data 生成，别手改）。高都是游戏的高（水面 0 = 它的 20 格）\n')
        f.write('return {\n')
        f.write('  zip = "%s",\n' % ZIP_SHA256)
        f.write('  bounds = { %s, %s }, ceiling = %s,\n' % (lua_num(RU['bounds'][0]), lua_num(RU['bounds'][1]), lua_num(RU['ceiling'] - LIFT)))
        f.write('  -- 据点：{ 编号, codex 起的名字, x, y, z }\n  sectors = {\n')
        for s in RU['sectors']: f.write('    { "%s", "%s", %s, %s, %s },\n' % (s[0], s[1], lua_num(s[2]), lua_num(s[3] - LIFT), lua_num(s[4])))
        f.write('  },\n')
        for key, note in (('roads', '六条进攻路线（前三条从西边出发到 A / B / C，后三条从东边）：一串 { x, z }'), ('links', '把路线连起来的岔路')):
            f.write('  -- %s\n  %s = {\n' % (note, key))
            for ln in RU[key]: f.write('    { %s },\n' % ', '.join('{ %s, %s }' % (lua_num(a), lua_num(c)) for a, _, c in ln))
            f.write('  },\n')
        f.write('  -- 河道中线：{ x, z, 宽 }（从北往南）\n  river = { %s },\n' % ', '.join('{ %s, %s, %s }' % (lua_num(a), lua_num(b), lua_num(c)) for a, b, c in RU['river']))
        f.write('  -- 瀑布落水的地方：{ x, y, z }\n  falls = { %s },\n' % ', '.join('{ %s, %s, %s }' % tuple(lua_num(v, 1) for v in q) for q in falls))
        f.write('  -- 挡车挡弹的零件（codex 标了碰撞的、撞不倒的那 %d 个）：{ 种, x, y, z, 长, 宽, 高（零件自己的轴）, rx, ry, rz（CFrame.fromOrientation）, 形状（1 方块、2 圆柱：轴是 X） }\n' % len(cols))
        f.write('  --   种：1 石灰岩 %d、2 大树的树干 %d、5 瀑布边的石柱 %d\n' % tuple(kinds[k] for k in (1, 2, 5)))
        f.write('  col = {\n')
        for c in cols:
            f.write('{%d,%s,%s,%s,%s,%s,%s,%s,%s,%s,%d},\n' % ((c[0],) + tuple(lua_num(v, 2) for v in c[1:7]) + tuple(lua_num(v, 4) for v in c[7:10]) + (c[10],)))
        f.write('  },\n')
        f.write('  -- 撞得倒、打得断的树（小树 %d 棵、椰树 %d 棵；编号 = 第几行，地点文件里这棵树的零件收在名叫 T<编号> 的模型里）：\n' % (tkinds[3], tkinds[4]))
        f.write('  --   { 种（3 小树、4 椰树）, 树根 x, y, z, 树干半径, 树高 }\n')
        f.write('  trees = {\n')
        for t in trees: f.write('{%d,%s,%s,%s,%s,%s},\n' % ((t[0],) + tuple(lua_num(v, 2) for v in t[1:4]) + (lua_num(t[4], 2), lua_num(t[5], 1))))
        f.write('  },\n')
        f.write('  -- 挡视线、不挡车的大灌木（%d 丛）：{ x, y, z, 水平半径, 上下半高 }\n' % len(soft))
        f.write('  soft = {\n')
        for q in soft: f.write('{%s,%s,%s,%s,%s},\n' % tuple(lua_num(v, 1) for v in q))
        f.write('  },\n}\n')
    # ---- 测试用的参考点
    import random
    rnd = random.Random(20261221)
    pts = [(-119, -470), (-24, 0), (96, 480), (-900, 0), (900, 0), (-1662, -1406), (1662, 1406), (-1700, -1500), (0, -1900), (2000, 0), (0, 1500), (-1664, 0)]
    for _ in range(400): pts.append((rnd.uniform(-1660, 1660), rnd.uniform(-1404, 1404)))
    for _ in range(80): pts.append((rnd.uniform(-2300, 2300), rnd.uniform(-2300, 2300)))
    with open(os.path.join(repo, 'tools', 'mock', 'mistfall_ref.lua'), 'w', encoding='utf-8') as f:
        f.write('-- 《雾冠河谷》地形函数的参考点（mist_place.py data 用同样的算法在 Python 里算的）：{ x, z, 高 }\nreturn {\n')
        for x, z in pts: f.write('{%r,%r,%r},\n' % (float(x), float(z), float(hf(x, z))))
        f.write('}\n')
    # ---- 写进地点文件的地形：±2048 格、水面挪到 0、底下垫岩石
    xs = (np.arange(PAD) + 0.5) * CELL - PAD * CELL / 2
    u = np.clip((xs - X0 - CELL / 2) / CELL, 0, W - 1); v = np.clip((xs - Z0 - CELL / 2) / CELL, 0, H - 1)
    iu = np.rint(u).astype(np.int64); iv = np.rint(v).astype(np.int64)
    hp = np.zeros((PAD, PAD)); mp = np.zeros((PAD, PAD), dtype=np.uint8)
    for j in range(PAD):
        z = xs[j]
        inside_z = Z0 <= z < Z0 + H * CELL
        for i in range(PAD):
            x = xs[i]
            if inside_z and X0 <= x < X0 + W * CELL:
                hp[j, i] = hq[int((z - Z0) // CELL), int((x - X0) // CELL)]
            else:
                hp[j, i] = round((hf(x, z) + LIFT) * 8)
            mp[j, i] = mat[iv[j], iu[i]]
    chunks = SG.from_height(hp.astype(np.int64), mp, y_shift=5, water_top=5, deep=3, floor_layers=27)
    blob = SG.encode(chunks)
    open(os.path.join(d, 'SmoothGrid.game.bin'), 'wb').write(blob)
    # 自己解一遍：每一列最高的实心体素对得上高度
    dec = SG.decode(blob)
    top = np.full((PAD, PAD), -1e9)
    for (cx, cy, cz), m, o in dec:
        mm3 = m.reshape(32, 32, 32); oo3 = o.reshape(32, 32, 32).astype(np.float64)
        solid = (mm3 > 1)
        lay = (np.arange(32) + cy * 32)[:, None, None]
        t = np.where(solid, lay + (oo3 + 1) / 256.0, -1e9).max(axis=0)          # [z][x]
        i0, j0 = (cx + PAD // 64) * 32, (cz + PAD // 64) * 32
        top[j0:j0 + 32, i0:i0 + 32] = np.maximum(top[j0:j0 + 32, i0:i0 + 32], t)
    err = np.abs(top * 4 - (hp / 8.0 - LIFT)).max()
    assert err < 1e-6, '写出来的地形和高度表差 %g 格' % err
    ys = sorted(set(c[0][1] for c in dec))
    print('数据模块写好了：MistfallH %d 行、MistfallMat、MistfallMeta（挡东西的零件 %d 个：%s；撞得倒的树 %d 棵：%s，一棵最多 %d 个零件；大灌木 %d 丛；瀑布 %d 处；据点 %d、路 %d + %d 条）' % (
        H, len(cols), dict(kinds), len(trees), dict(tkinds), max(t['n'] for t in groups), len(soft), len(falls), len(RU['sectors']), len(RU['roads']), len(RU['links'])))
    print('地形：%d 块、%d 字节（±%d 格，块的 Y 从 %d 到 %d），解回来每一列的高和表一样' % (len(dec), len(blob), PAD * CELL // 2, ys[0], ys[-1]))
    json.dump({'zip': ZIP_SHA256, 'lift': LIFT, 'grid_bytes': len(blob), 'grid_sha256': hashlib.sha256(blob).hexdigest(), 'colliders': total_coll,
               'solid': len(cols), 'trees': len(trees)},
              open(os.path.join(d, 'mistfall.json'), 'w'))

def verify(d):
    import smoothgrid as SG
    R = load(d)
    gen = SG.encode(SG.from_height(R['hq'], R['mat']))
    ok = gen == R['grid']
    print('照高度表重新生成 codex 的地形：%s（%d / %d 字节）' % ('一个字节不差' if ok else '不一样', len(gen), len(R['grid'])))
    re2 = SG.encode({c: (m, o) for c, m, o in SG.decode(R['grid'])})
    print('解开再编回去：%s' % ('一个字节不差' if re2 == R['grid'] else '不一样'))
    if not ok or re2 != R['grid']: raise SystemExit(1)

def check(place, d, pylib):
    """出好的地点文件读回来核对（只读数据）：地形是不是那一份、标记、零件都不碰撞、树的模型、codex 的对战脚本没混进来"""
    import numpy as np
    sys.path.insert(0, os.path.join(os.path.dirname(HERE), 'vermilion')); sys.path.insert(0, pylib)
    import rbxl_read, zstandard, lz4.block
    import smoothgrid as SG
    info = json.load(open(os.path.join(d, 'mistfall.json')))
    R = rbxl_read.load(place, lz4mod=lz4.block, zstdmod=zstandard)
    bad = []
    def ok(cond, msg):
        print(('  通过 ' if cond else '  不对 ') + msg)
        if not cond: bad.append(msg)
    def names(cls): return [x.decode('utf-8', 'replace') for x in R.classes[cls]['props']['Name'][1]] if cls in R.classes else []
    # 地形
    T = R.classes['Terrain']
    t, v = T['props']['SmoothGrid']
    grid = v[0]
    ok(hashlib.sha256(grid).hexdigest() == info['grid_sha256'] and len(grid) == info['grid_bytes'],
       '地形（Terrain.SmoothGrid，属性类型 0x%02X，%d 字节）就是 mist_place.py data 出的那一份' % (t, len(grid)))
    pg = T['props'].get('PhysicsGrid')
    ok(pg is None or len(pg[1][0]) <= 4, '没带 PhysicsGrid（引擎照体素自己重建碰撞）：%s' % ('没有这一项' if pg is None else '%d 字节' % len(pg[1][0])))
    at = T['props'].get('AttributesSerialize')
    ver = re.search(r'Map\.TERRAIN_VER = "([^"]+)"', open(os.path.join(os.path.dirname(os.path.dirname(HERE)), 'src', 'ReplicatedStorage', 'MapMistfall.lua'), encoding='utf-8').read()).group(1)
    ok(at is not None and b'Baked' in at[1][0] and ('mistfall|' + ver).encode() in at[1][0], 'Terrain 属性 Baked = mistfall|%s' % ver)
    W = R.classes['Workspace']
    wa = W['props'].get('AttributesSerialize')
    ok(wa is not None and b'MapName' in wa[1][0] and b'mistfall' in wa[1][0] and b'MfCodex' in wa[1][0], 'Workspace 属性 MapName = mistfall、MfCodex')
    se = W['props'].get('StreamingEnabled')
    ok(se is not None and bool(se[1][0]), '流式加载开着')
    # 解开地形：随机两百列，最高的实心体素和高度表对得上
    Rr = load(d)
    hf = height_fn(Rr['hq'])
    dec = {c: (m, o) for c, m, o in SG.decode(grid)}
    import random
    rnd = random.Random(7)
    worst = 0.0
    for _ in range(200):
        x, z = rnd.uniform(-1600, 1600), rnd.uniform(-1380, 1380)
        ix, iz = int(math.floor(x / 4)), int(math.floor(z / 4))
        top = None
        for cy in (3, 2, 1, 0, -1):
            c = dec.get((ix // 32, cy, iz // 32))
            if c is None: continue
            m = c[0].reshape(32, 32, 32)[:, iz % 32, ix % 32]; o = c[1].reshape(32, 32, 32)[:, iz % 32, ix % 32]
            sol = [k for k in range(32) if m[k] > 1]
            if sol:
                k = sol[-1]; top = ((cy * 32 + k) + (int(o[k]) + 1) / 256.0) * 4
                break
        want = Rr['hq'][int((z - Z0) // CELL), int((x - X0) // CELL)] / 8.0 - LIFT
        if top is None: worst = 1e9
        else: worst = max(worst, abs(top - want))
    ok(worst < 1e-6, '地点文件里的地形解开，随机 200 列的高和 codex 的高度表（往下挪 20 格）最多差 %.2g 格' % worst)
    # 零件：Rainforest 底下的都不碰撞
    par = R.parent
    F = R.classes['Folder']; fn = names('Folder')
    ws_ref = int(W['refs'][0])
    rf = [int(F['refs'][i]) for i, n in enumerate(fn) if n == 'Rainforest' and par.get(int(F['refs'][i])) == ws_ref]   # 里面还有一类也叫 Rainforest
    ok(len(rf) == 1, 'Workspace.Rainforest 在')
    under = {}
    def in_rf(ref):
        chain = []
        r = ref
        while r not in under and r in par and par[r] != -1 and r != rf[0]:
            chain.append(r); r = par[r]
        res = under.get(r, r == rf[0])
        for c in chain: under[c] = res
        return res
    P = R.classes['Part']
    refs = P['refs'].tolist()
    cc = P['props']['CanCollide'][1]; cq = P['props']['CanQuery'][1]
    pos = P['props']['CFrame'][1]['pos']
    n_rf = n_coll = 0; lo = 1e9
    for i, r in enumerate(refs):
        if rf and in_rf(r):
            n_rf += 1
            if cc[i] or cq[i]: n_coll += 1
            lo = min(lo, float(pos[i][1]))
    ok(n_rf == 30822 and n_coll == 0, 'Rainforest 底下 %d 个零件，会碰撞 / 挡射线的 %d 个；最低的在 y = %.1f' % (n_rf, n_coll, lo))
    mn = names('Model')
    nt = sum(1 for n in mn if re.match(r'^T\d+$', n))
    ok(nt == info['trees'], '撞得倒的树 %d 棵各有一个 T<编号> 模型（%d）' % (info['trees'], nt))
    ok('MistfallKit' in fn and 'Plants' in fn and 'Sites' in names('StringValue'), '小植物的原型和摆放表在（ReplicatedStorage.MistfallKit）')
    # codex 的对战脚本没混进来；游戏的脚本在
    sc, ls, ms = names('Script'), names('LocalScript'), names('ModuleScript')
    # （游戏自己也有叫 Battle、Optics 的模块：只看 codex 独有的名字）
    stray = [n for n in ('Pilot',) if n in ls] + [n for n in ('Fleet', 'Monsoon', 'Botany', 'RiverFX') if n in ms] + [n for n in ('RiverFX_Local', 'SurveyPoint') if n in names('Part')]
    ok(not stray and 'Valley' not in fn, 'codex 自己的对战脚本没带进来（%s）' % (' '.join(stray) or '没有'))
    need = ['MapMistfall', 'MistfallTerrain', 'MistfallH', 'MistfallMat', 'MistfallMeta', 'MistfallBuild', 'MistfallView', 'AirMotion', 'Config']
    ok(all(n in ms for n in need), '游戏的模块在：' + '、'.join(need))
    src = R.classes['ModuleScript']['props']['Source'][1][ms.index('Config')].decode('utf-8', 'replace')
    print('  构建标记：' + re.search(r'Config\.Build = "[^"]*"', src).group(0))
    print('  实例 %d 个；文件 %d 字节' % (sum(len(c['refs']) for c in R.classes.values()), os.path.getsize(place)))
    if bad: raise SystemExit('不对 %d 处' % len(bad))
    print('全部通过')

if __name__ == '__main__':
    a = sys.argv[1:]
    if len(a) == 3 and a[0] == 'fetch': fetch(a[1], a[2])
    elif len(a) == 3 and a[0] == 'data': data(a[1], a[2])
    elif len(a) == 2 and a[0] == 'verify': verify(a[1])
    elif len(a) == 4 and a[0] == 'check': check(a[1], a[2], a[3])
    else: raise SystemExit(__doc__ or '用法见文件头')
