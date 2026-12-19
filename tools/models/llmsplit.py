#!/usr/bin/env python3
# Roblox全面大战场——把 M270 火箭炮原模型里焊在车体上的发射箱（发射装填模块 LLM：笼架、两个 6 联装火箭巢、装填吊臂、两根斜撑）
#   切出来做成会转、会俯仰的「炮」（12-11 B 第七十五包，用户「做 继续打磨」：接第七十四包「导弹发射车啥的也搞起来」）。
#   原模型（models/veh/m270.glb，网页版转过来的）里发射箱是「向左转 90°、仰 28.5°」的发射姿势，开车时也这样；整车还往右偏了 1.1 格。
#   这个脚本：
#     · 按连通块挑出发射箱的零件（块中心离地 > 4.3 格、在车中心往后 > 0.5 格：驾驶室后壁的百叶窗、扶手在 0.5 格以前，挑不到）；
#     · 装填吊臂（笼架顶上那副梯子形的架子，原模型整个伸出箱口 3.5 格：装填时才伸）沿箱子轴线缩回箱口以内；
#     · 绕俯仰轴（箱底后端搭在发射舱边上那条线）压平，再绕方位轴（发射舱中心的竖线）转回正前——行军姿势：发射箱平躺在发射舱上、箱口朝驾驶室；
#     · 写回 GLB：被切过的原块剩下的部分改名 Body_1x / Body_2x（rep 顶替原块：Studio 里没重新导入就照旧用原块），发射箱按材质拼成 Gun_L1… 几块；
#     · 写 ImportedMeta 的 m270 那一行：新块、炮塔转轴 tur、俯仰轴 gun、整车偏移 off（往左挪 1.1 格回到车中心，VehModels 对所有块和转轴都加上）；
#     · 打印游戏里要用的数（VehDefs D.m270：转轴、俯仰轴、12 个火箭巢管口、发射箱命中盒）。
#   量法（12-11，Blender / numpy）：发射箱零件里长于 3 格的边，方向直方图最多的是 28.5°（1343 条）；箱口那头一排圆顶是火箭头（左上），
#     右下低处的圆圈是火箭巢尾部的封盖；发射舱（托盘，Body_1 的一块，宽 6.7、长 8.6）跟车体对齐、不转；履带中心 X = 1.1
#   用法（仓库根目录）：python3 -I tools/models/llmsplit.py m270 [preview=<目录>] [to=<另存的 glb>]
#     preview：只算、不写文件，在目录里存各块变换后的点云（给渲染脚本核对）；to：GLB 另存到别处（不改元数据）
import json, math, os, re, subprocess, sys, tempfile
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glbio
from erasplit import components, compact, lua

ROOT = os.getcwd()
META = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'ImportedMeta.lua')

SPEC = {
    'm270': {
        'orig': '180d2b4b2c0fb4802363c06c2aefb3629a8d9607',   # 切之前的 models/veh/m270.glb（git blob）
        'theta': 28.5,          # 原模型发射箱的仰角（度）：箱口那头高
        'yaw': -90.0,           # 原模型发射箱的方位（度，往右为正）：转到左边
        'pick': (4.3, 0.5),     # 连通块中心 Y > 4.3 且 Z > 0.5 的是发射箱
        'piv': (-1.9, 6.2),     # 俯仰轴在箱子坐标里的位置（u 沿火箭巢往箱口、w 箱子的「上」）：箱底后端搭在发射舱边上
        'axis': (1.1, 4.6, 5.39),   # 方位轴（原模型坐标）：发射舱中心（X = 履带中心 1.1、Z = 箱子左右的中心）；Y 取发射舱上沿
        'boom': (7.5, 8.13),    # 箱子坐标 u 的最小值大于 7.5 的是装填吊臂：缩回到最远端和笼架前沿（u 8.13）齐平
        'off': (-1.1, 0.0, 0.0),   # 整车偏移：原模型往右偏 1.1 格（履带中心），画的时候挪回车中心
    },
}


def load(key):
    sp = SPEC[key]
    raw = subprocess.run(['git', '-C', ROOT, 'cat-file', 'blob', sp['orig']], capture_output=True, check=True).stdout
    path = os.path.join(tempfile.gettempdir(), 'llmsplit_%s_orig.glb' % key)
    open(path, 'wb').write(raw)
    J, BIN = glbio.read_glb(path)
    return J, BIN, glbio.meshes(J, BIN)


def frames(sp):
    th = math.radians(sp['theta'])
    U = np.array([-math.cos(th), math.sin(th), 0.0])   # 原模型里沿火箭巢指向箱口（往左、往上）
    W = np.array([math.sin(th), math.cos(th), 0.0])    # 箱子的「上」
    return th, U, W


def transform(sp):
    """原模型坐标 → 行军姿势（还是原模型坐标，不含整车偏移）：返回 (点的变换, 方向的变换, 俯仰轴的点)"""
    th, U, W = frames(sp)
    pu, pw = sp['piv']
    A = np.array(sp['axis'])
    P = U * pu + W * pw                       # 俯仰轴上的一点（原模型）；轴沿 Z，取在箱子左右的中线上（Z 同方位轴）
    P[2] = A[2]
    c, s = math.cos(th), math.sin(th)

    def rot_dir(d):
        d = np.asarray(d, dtype=np.float64)
        # ① 绕 Z 转 +θ（压平：箱口方向 U → −X）
        x = d[..., 0] * c - d[..., 1] * s
        y = d[..., 0] * s + d[..., 1] * c
        z = d[..., 2]
        # ② 绕竖轴转到正前（方位 −90° → 0°）：−X → −Z（x, z）→（−z, x）
        return np.stack([-z, y, x], axis=-1)

    def rot_pt(p):
        p = np.asarray(p, dtype=np.float64)
        q = p - P
        x = q[..., 0] * c - q[..., 1] * s + P[0]
        y = q[..., 0] * s + q[..., 1] * c + P[1]
        z = q[..., 2] + P[2]
        return np.stack([A[0] - (z - A[2]), y, A[2] + (x - A[0])], axis=-1)

    piv = rot_pt(P)
    return rot_pt, rot_dir, piv


def pick(sp, ms):
    """每块网格：哪些三角形是发射箱（-1 不是；0 是；1 是装填吊臂）"""
    th, U, W = frames(sp)
    y0, z0 = sp['pick']
    own = {}
    for mi, m in enumerate(ms):
        pn = glbio.part_name(m.node)
        if not pn.startswith('Body') or len(m.idx) == 0:
            continue
        tl, k = components(m.P, m.idx)
        a = np.full(len(m.idx), -1)
        for ci in range(k):
            ti = np.nonzero(tl == ci)[0]
            pts = m.P[m.idx[ti].reshape(-1)]
            cc = pts.mean(axis=0)
            if cc[1] > y0 and cc[2] > z0:
                a[ti] = 1 if (pts @ U).min() > sp['boom'][0] else 0
        if (a >= 0).any():
            own[mi] = a
    return own


def main():
    key = sys.argv[1] if len(sys.argv) > 1 else 'm270'
    opt = dict(x.split('=', 1) for x in sys.argv[2:] if '=' in x)
    sp = SPEC[key]
    J, BIN, ms = load(key)
    BIN = bytearray(BIN)
    th, U, W = frames(sp)
    rot_pt, rot_dir, piv = transform(sp)
    own = pick(sp, ms)
    # 装填吊臂缩回去多少（沿 −U）
    boomU = max(float((ms[mi].P[ms[mi].idx[a == 1].reshape(-1)] @ U).max()) for mi, a in own.items() if (a == 1).any())
    dU = boomU - sp['boom'][1]
    print('发射箱：%d 块网格里挑出 %d 个三角形（装填吊臂 %d 个，缩回 %.2f 格）' % (
        len(own), sum(int((a >= 0).sum()) for a in own.values()), sum(int((a == 1).sum()) for a in own.values()), dU))

    # 每块网格原样的顶点属性；发射箱用到的顶点变换到行军姿势
    raw, moved = {}, {}
    for mi, a in own.items():
        m = ms[mi]
        pr = J['meshes'][m.mi]['primitives'][m.pi]
        d = {}
        for name, ai in pr['attributes'].items():
            d[name] = m.P if name == 'POSITION' else (m.N if name == 'NORMAL' and m.N is not None else glbio.accessor(J, BIN, ai).astype(np.float64))
        raw[mi] = d
        boomV = np.zeros(len(m.P), bool)
        boomV[np.unique(m.idx[a == 1].reshape(-1))] = True
        P = m.P.copy()
        P[boomV] -= U * dU
        md = dict(d)
        md['POSITION'] = rot_pt(P)
        if 'NORMAL' in d:
            md['NORMAL'] = rot_dir(d['NORMAL'])
        moved[mi] = md

    new_nodes, meta = [], {}
    old = old_meta(key)
    off = np.array(sp['off'])

    def add_node(name, pieces, src):
        """pieces：[(网格号, 三角形号数组)]；src：用哪套顶点属性（raw 原样 / moved 变换过的）；返回 (中心, 大小)（原模型坐标）"""
        keys = sorted(src[pieces[0][0]].keys())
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
                cols[k].append(src[mi][k][used])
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
            ad = {'bufferView': len(J['bufferViews']) - 1, 'componentType': 5126, 'count': int(arr.shape[0]),
                  'type': {2: 'VEC2', 3: 'VEC3', 4: 'VEC4'}[arr.shape[1]]}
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
        return ctr, hi - lo

    def r3(v):
        return [round(float(x), 3) for x in v]

    # 发射箱：按材质拼块（同一种材质、同一套顶点属性的拼成一块）
    groups = {}
    for mi, a in own.items():
        k = (ms[mi].mat, tuple(sorted(moved[mi].keys())))
        groups.setdefault(k, []).append((mi, np.nonzero(a >= 0)[0]))
    allL = []
    for j, (k, pl) in enumerate(sorted(groups.items(), key=lambda kv: -sum(len(t) for _, t in kv[1]))):
        name = 'Gun_L%d' % (j + 1)
        c, s = add_node(name, pl, moved)
        src0 = glbio.part_name(ms[pl[0][0]].node)
        e = {kk: v for kk, v in old.get(src0, {}).items() if kk in ('col', 'met', 'a', 'm')}
        e.update({'g': 'Gun', 'c': r3(c), 's': r3(s)})
        meta[name] = e
        for mi, ti in pl:
            allL.append(moved[mi]['POSITION'][np.unique(ms[mi].idx[ti].reshape(-1))])
        print('  %-7s ← %s（%d 个三角形）' % (name, '、'.join(glbio.part_name(ms[mi].node) for mi, _ in pl), sum(len(t) for _, t in pl)))
    # 被切过的原块：剩下的三角形换个名字（rep 顶替原块）
    gone = []
    for mi, a in own.items():
        m = ms[mi]
        pn = glbio.part_name(m.node)
        rest = np.nonzero(a < 0)[0]
        gone.append(m.ni)
        if len(rest) == 0:
            continue
        name = pn + 'x'
        c, s = add_node(name, [(mi, rest)], raw)
        e = {kk: v for kk, v in old.get(pn, {}).items() if kk not in ('c', 's', 'rep')}
        e.update({'c': r3(c), 's': r3(s), 'rep': [pn], 'g': 'Body'})
        meta[name] = e
        print('  %-7s → %-8s 留 %d / %d 个三角形' % (pn, name, len(rest), len(a)))

    # 游戏里要用的数（都按「挪回车中心以后」的坐标：原模型坐标 + off）
    A = np.array(sp['axis'])
    tur = A + off
    gun = piv + off
    L = np.concatenate(allL) + off
    lo, hi = L.min(axis=0), L.max(axis=0)
    print('方位轴 tur = %s，俯仰轴 gun = %s（相对方位轴 %s）' % (r3(tur), r3(gun), r3(gun - tur)))
    print('行军姿势的发射箱包围盒（相对俯仰轴）：lo %s hi %s；中心 %s、大小 %s' % (r3(lo - gun), r3(hi - gun), r3((lo + hi) / 2 - gun), r3(hi - lo)))
    # 12 个火箭巢管口：管子那几块（原模型里沿 Z 宽约 1.24 格、u 从 −2.25 到 8.56）的前端面中心
    tubes = []
    for mi, a in own.items():
        m = ms[mi]
        tl, k = components(m.P, m.idx)
        for ci in range(k):
            ti = np.nonzero(tl == ci)[0]
            if not (a[ti] == 0).all():
                continue
            pts = m.P[m.idx[ti].reshape(-1)]
            zr = pts[:, 2].max() - pts[:, 2].min()
            ur = (pts @ U).max() - (pts @ U).min()
            wr = (pts @ W).max() - (pts @ W).min()
            if 1.1 < zr < 1.35 and ur > 10 and wr < 1.4:
                q = rot_pt(pts) + off
                tubes.append((round(float((q[:, 0].min() + q[:, 0].max()) / 2), 2), round(float((q[:, 1].min() + q[:, 1].max()) / 2), 2), round(float(q[:, 2].min()), 2)))
    # 每根管子有内外两层（两块）：按管口的左右、高低归到一起，取最靠前的那个端面
    uniq = {}
    for t in tubes:
        k2 = (round(t[0] / 0.3), round(t[1] / 0.3))
        if k2 not in uniq or t[2] < uniq[k2][2]:
            uniq[k2] = t
    tubes = sorted(uniq.values(), key=lambda t: (-t[1], -t[0]))
    print('火箭巢管口（相对俯仰轴，%d 个）：' % len(tubes))
    for t in tubes:
        d = np.array(t) - gun
        print('    V(%.2f, %.2f, %.2f)' % tuple(d))
    if opt.get('preview'):
        os.makedirs(opt['preview'], exist_ok=True)
        np.save(os.path.join(opt['preview'], 'llm_stow.npy'), L)
        print('只预览，没写文件')
        return
    # 场景：旧节点拿掉，新节点接在场景根上
    for sc in J['scenes']:
        sc['nodes'] = [i for i in sc['nodes'] if i not in gone] + new_nodes
    for n in J['nodes']:
        if 'children' in n:
            n['children'] = [i for i in n['children'] if i not in gone]
    J, BIN2 = compact(J, BIN)
    dst = opt.get('to') or os.path.join(ROOT, 'models', 'veh', key + '.glb')
    size = glbio.write_glb(dst, J, BIN2)
    print('写好了 %s（%.1f MB）' % (os.path.relpath(dst, ROOT) if dst.startswith(ROOT) else dst, size / 1e6))
    if opt.get('to'):
        return
    muz = round(float(max(0.0, -((L[:, 2].min()) - gun[2]))), 3)
    # 整车包围盒（行军姿势，原模型坐标）：没动过的原块 + 切剩的 + 发射箱。元数据原来的 hull / w / h / len 是发射箱转在侧面、抬着时量的
    #   （宽 12.3、高 13.4）——VehModels 按 hull 的宽、长缩放看不见的悬挂弹簧，宽了一截
    pts = [ms[mi].P[np.unique(ms[mi].idx.reshape(-1))] for mi in range(len(ms)) if mi not in own]
    for mi, a in own.items():
        rest = np.nonzero(a < 0)[0]
        if len(rest):
            pts.append(ms[mi].P[np.unique(ms[mi].idx[rest].reshape(-1))])
    pts.append(np.concatenate(allL))
    Pall = np.concatenate(pts)
    sz = Pall.max(axis=0) - Pall.min(axis=0)
    w, h, ln = (round(float(v), 3) for v in sz)
    print('整车（行军姿势）宽 %.2f、高 %.2f、长 %.2f' % (w, h, ln))
    write_meta(key, meta, {'tur': r3(tur - off), 'gun': r3(gun - off), 'muz': muz, 'off': r3(off), 'hull': [w, h, ln], 'w': w, 'h': h, 'len': ln})


ENTRY = r' = \{ [^{}]*(?:\{[^{}]*\}[^{}]*)*\}, '
GEN = r'(?:Body_\d+x|Gun_L\d+)'


def old_meta(key):
    """ImportedMeta 里这个模型现有的块：{ 名字: { col, met, a, m } }"""
    txt = open(META, encoding='utf-8').read()
    i = txt.find('\n    %s = { ' % key)
    line = txt[i + 1:txt.find('\n', i + 1)]
    out = {}
    j = line.find('parts = { ') + len('parts = { ')
    for m in re.finditer(r'(\w+)' + ENTRY, line[j:]):
        body = m.group(0)
        e = {}
        mm = re.search(r'[ {]col = \{ (\d+), (\d+), (\d+) \}', body)
        if mm:
            e['col'] = [int(mm.group(1)), int(mm.group(2)), int(mm.group(3))]
        mm = re.search(r'[ {]a = ([\d.]+)', body)
        if mm:
            e['a'] = float(mm.group(1))
        if re.search(r'[ {]met = true', body):
            e['met'] = True
        mm = re.search(r'[ {]m = "(\w+)"', body)
        if mm:
            e['m'] = mm.group(1)
        out[m.group(1)] = e
    return out


def write_meta(key, meta, top):
    """ImportedMeta 里这个模型那一行：去掉上次切出来的块，新块加在 parts 最前面；tur / gun / muz / off 改成这次算的（原块的元数据留着）"""
    lines = open(META, encoding='utf-8').read().split('\n')
    tag = '    %s = { ' % key
    k = next((i for i, ln in enumerate(lines) if ln.startswith(tag)), None)
    assert k is not None, 'ImportedMeta 里没有 %s' % key
    ln = lines[k]
    for fld in top:   # 行首的几个字段（原来有就换掉）
        ln = re.sub(r'(?<=[{ ])%s = (\{ [^{}]* \}|[-\d.]+), ' % fld, '', ln)
    j = ln.find('parts = { ') + len('parts = { ')
    head, tail = ln[:j], ln[j:]
    tail = re.sub(GEN + ENTRY, '', tail)
    add = ''.join('%s = %s, ' % (name, lua(meta[name])) for name in sorted(meta))
    # 行首字段全加在 credit 后面（按名字排；Lua 表里顺序无所谓）。原来 tur 跟在 parts 后面、w 前面——w 也重算以后
    #   tail 里找不到 w 了，tur 就丢了（12-11 跑出来过）：一律放前面
    pre = ''.join('%s = %s, ' % (f, lua(top[f])) for f in sorted(top))
    head = re.sub(r'(credit = "[^"]*", )', lambda m: m.group(1) + pre, head, count=1)
    lines[k] = head + add + tail
    open(META, 'w', encoding='utf-8').write('\n'.join(lines))
    print('写好了 %s：%s 加了 %d 块（%s）' % (os.path.relpath(META, ROOT), key, len(meta), '、'.join(sorted(top))))


if __name__ == '__main__':
    main()
