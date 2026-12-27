#!/usr/bin/env python3
# Roblox全面大战场——把爱国者发射车（M903 发射架 + M860 半挂车）原模型里焊在车架上的四条支腿切出来，做成会收、会放的
#   （12-11 B 第七十六包，用户「继续打磨」：接第七十四包的起竖——原来发射架会起竖、会放平，四条支腿却一直伸在车外、千斤顶落地，开着车也这样）。
#   原模型（models/veh/patriot.glb，网页版转过来的）是放列的样子：四条支腿（每条上下两根横梁、侧板、千斤顶、方垫板）从车架两侧伸出，整车宽 16 格（5.7 米）。
#   真车（公开资料）：M860 半挂车每侧两条支腿，行军时收起来宽 9.5 英尺（2.9 米），放列时放下 21.5 英尺（6.55 米）、调平；能在 10° 的坡上放列。
#     资料里只说「支腿抬起 / 放下」（outriggers up / down），没查到具体机构——这里做成：千斤顶先往上提，整条支腿再绕车架边上的铰链（横梁里端、上沿）
#     往上折 75°，斜竖在车的四个角上（千斤顶横在顶上、垫板朝外）；放列反过来：支腿先放平，千斤顶再落地。
#     量过的（12-11，三角形穿三角形逐对查，tools 外的脚本）：
#       · 横梁缩进车架：模型里支腿是 X 形桁架臂，两边的桁架会在车架中间交叉穿出来；
#       · 折 90°：前面两条插进放平的发射箱（箱口外露的弹头、箱侧的导轨），80° 也还碰；75° 四条都不碰车身、不碰发射箱（收起来宽 11.8 格）；
#       · 水平转到车身两侧：前面两条擦着车架，后面两条往前转撞车轮、往后转伸出车尾 5 格
#   这个脚本：
#     · 按连通块点名挑出四条支腿（SPEC legs：Body_2 的连通块编号，erasplit.components 的编号；每条 12 块，四条一一对应、左右镜像），
#       再把藏在横梁里的小件（包围盒落在两根横梁合起来的盒子里的连通块，不含车架上的套筒）并进去；
#     · 每条分两块：横梁 Leg_A1…4（两根横梁、侧板、撑杆、横梁里的小件）、千斤顶 Leg_J1…4（离车中心 6 格以外、中心低于 2 格的：千斤顶、垫板、销子）；
#       1 左前、2 右前、3 左后、4 右后（前 = −Z）；
#     · 写回 GLB：Body_2 剩下的部分改名 Body_2x（rep 顶替原块：Studio 里没重新导入就照旧用原块，支腿还是一直伸着）；支腿各块照原模型的位置（伸出、落地）；
#     · 写 ImportedMeta 的 patriot 那一行：新块（g = "Leg"，lg 第几条，lk = "a" 横梁 / "j" 千斤顶，hp 铰链）；
#       整车宽、高、长（hull / w / h / len）按不带支腿、不带发射架的半挂车重量——原来是 Body_2 连伸出来的支腿量的（宽 16 格），
#       VehModels 按它的宽把看不见的悬挂弹簧摆到了 ±6.5 格（车轮在 ±3.1）；元数据的 hull / w 只有这一处用
#   收放（VehDefs D.patriot.legs，VehModels / View 照它摆；SPEC 的 fold / lift 和它一样，只用来量收起来的整车大小、画预览）：
#     千斤顶沿支腿的「上」提 lift 格，支腿绕铰链（元数据 hp：横梁里端、上横梁的上沿）往上折 fold 度；
#     放下：先放平支腿、再落千斤顶；收起：先提千斤顶、再折起支腿
#   用法（仓库根目录）：python3 -I tools/models/legsplit.py patriot [preview=<目录>] [to=<另存的 glb>] [pose=stow]
#     preview：只算、不写文件，在目录里画放下 / 收起两种样子的正视、俯视、侧视图（横梁红、千斤顶蓝，核对用）；
#     to：GLB 另存到别处（不改元数据）；pose=stow：另存的 GLB 里支腿摆成收起的样子（给 Blender 渲预览图）
import os, re, subprocess, sys, tempfile
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glbio
from erasplit import components, compact, lua

ROOT = os.getcwd()
META = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'ImportedMeta.lua')

SPEC = {
    'patriot': {
        'orig': '9fb9199513db2eaaef20776405f82471ff7dafda',   # 切之前的 models/veh/patriot.glb（git blob）
        'part': 'Body_2',
        # 每条支腿的连通块（顺序一一对应：上横梁、下横梁、侧板、顶上的小板、撑杆、千斤顶、垫板、垫板销 ×2、横梁端头的小板、千斤顶销 ×2）
        'legs': [
            [16, 13, 19, 21, 23, 9, 1, 4, 17, 11, 10, 5],                  # 1 左前
            [181, 180, 204, 206, 202, 209, 212, 220, 211, 216, 215, 219],  # 2 右前
            [14, 12, 18, 20, 22, 6, 0, 3, 15, 8, 7, 2],                    # 3 左后
            [179, 178, 203, 205, 201, 207, 210, 218, 208, 213, 214, 217],  # 4 右后
        ],
        'jack': (6.0, 2.0),   # 中心离车中心 > 6 格、中心高 < 2 格的是千斤顶那一组
        'fold': 75.0,         # 支腿往上折多少度（同 VehDefs D.patriot.legs.fold）：90° 前面两条插进放平的发射箱
        'lift': 0.9,          # 千斤顶往上提多少格（同 legs.lift）：垫板提到下横梁外端底下（再高垫板就顶进横梁了，pick 里查）
    },
}


def load(key):
    sp = SPEC[key]
    raw = subprocess.run(['git', '-C', ROOT, 'cat-file', 'blob', sp['orig']], capture_output=True, check=True).stdout
    path = os.path.join(tempfile.gettempdir(), 'legsplit_%s_orig.glb' % key)
    open(path, 'wb').write(raw)
    J, BIN = glbio.read_glb(path)
    return J, BIN, glbio.meshes(J, BIN)


def pick(sp, m):
    """Body_2 的每个三角形归哪一块：-1 留在车架上；2j 第 j+1 条的横梁；2j+1 第 j+1 条的千斤顶。返回 (标号, 每条腿的说明)"""
    tl, k = components(m.P, m.idx)
    lo = np.full((k, 3), np.inf)
    hi = np.full((k, 3), -np.inf)
    for ci in range(k):
        pts = m.P[m.idx[tl == ci].reshape(-1)]
        lo[ci], hi[ci] = pts.min(axis=0), pts.max(axis=0)
    ctr = (lo + hi) / 2
    named = set(c for leg in sp['legs'] for c in leg)
    assert max(named) < k, '连通块编号超出了（%d 块）：模型变了？' % k
    lab = np.full(len(m.idx), -1)
    info = []
    jx, jy = sp['jack']
    for j, ids in enumerate(sp['legs']):
        # 两根横梁（最长的两块，沿 X）：合起来的盒子里藏着的小件也并进横梁（车架上的套筒比横梁宽，落不进去）
        beams = sorted(ids, key=lambda c: -(hi[c][0] - lo[c][0]))[:2]
        blo = np.minimum(lo[beams[0]], lo[beams[1]]) - 0.03
        bhi = np.maximum(hi[beams[0]], hi[beams[1]]) + 0.03
        extra = [c for c in range(k) if c not in named and np.all(lo[c] >= blo) and np.all(hi[c] <= bhi)]
        side = 1 if ctr[beams[0]][0] > 0 else -1
        arm, jack = [], []
        for c in list(ids) + extra:
            (jack if (abs(ctr[c][0]) > jx and ctr[c][1] < jy) else arm).append(c)
        # 千斤顶那一组得有一块竖着的长条（千斤顶本身）和一块扁的（垫板）
        hs = [hi[c][1] - lo[c][1] for c in jack]
        assert max(hs) > 2.0 and min(hs) < 0.3, '第 %d 条腿的千斤顶没挑对：%s' % (j + 1, jack)
        for c in arm:
            lab[tl == c] = 2 * j
        for c in jack:
            lab[tl == c] = 2 * j + 1
        # 铰链：横梁里端（两根横梁离车中心最近的地方）、上沿（里端 0.3 格以内最高的点）；Z 取两根横梁的中线
        A = m.P[np.unique(m.idx[lab == 2 * j].reshape(-1))]
        xin = min((lo[b][0] if side > 0 else -hi[b][0]) for b in beams)   # 里端离车中线多远
        near = A[np.abs(np.abs(A[:, 0]) - xin) < 0.3]
        hinge = np.array([side * xin, near[:, 1].max(), (blo[2] + bhi[2]) / 2])
        # 千斤顶能提多高：垫板（千斤顶那一组里最扁的一块）的上沿提上去，不能顶到它正上方的横梁
        pad = min(jack, key=lambda c: hi[c][1] - lo[c][1])
        above = A[(A[:, 0] > lo[pad][0]) & (A[:, 0] < hi[pad][0]) & (A[:, 2] > lo[pad][2]) & (A[:, 2] < hi[pad][2])]
        room = float(above[:, 1].min() - hi[pad][1]) if len(above) else 9.0
        assert sp['lift'] <= room + 1e-6, '第 %d 条腿的千斤顶提 %.2f 格会顶到横梁（只有 %.2f 格）' % (j + 1, sp['lift'], room)
        info.append({'side': side, 'arm': arm, 'jack': jack, 'extra': extra, 'hinge': hinge, 'room': room})
    return lab, info


def rotz(th):
    c, s = np.cos(th), np.sin(th)
    return np.array([[c, -s, 0.0], [s, c, 0.0], [0.0, 0.0, 1.0]])


def stow_pts(sp, P, it, kind):
    """收起来的样子（车的坐标）：千斤顶沿支腿的「上」提 lift，整条绕铰链（沿 Z 的轴）往上折 fold 度（左边的转 −fold、右边的转 +fold：外端朝上）"""
    h = it['hinge']
    q = P - h
    if kind == 1:
        q = q + np.array([0.0, sp['lift'], 0.0])
    R = rotz(np.radians(sp['fold']) * it['side'])
    return q @ R.T + h


def main():
    key = sys.argv[1] if len(sys.argv) > 1 else 'patriot'
    opt = dict(x.split('=', 1) for x in sys.argv[2:] if '=' in x)
    sp = SPEC[key]
    J, BIN, ms = load(key)
    BIN = bytearray(BIN)
    mi = next(i for i, m in enumerate(ms) if glbio.part_name(m.node) == sp['part'])
    m = ms[mi]
    lab, info = pick(sp, m)
    for j, it in enumerate(info):
        print('支腿 %d（%s）：横梁 %d 块（其中横梁里的小件 %s）、千斤顶 %d 块；%d / %d 个三角形；铰链 %s；千斤顶最多能提 %.2f 格' % (
            j + 1, '右' if it['side'] > 0 else '左', len(it['arm']), it['extra'] or '无', len(it['jack']),
            int((lab == 2 * j).sum()), int((lab == 2 * j + 1).sum()), [round(float(v), 3) for v in it['hinge']], it['room']))
    stow = opt.get('pose') == 'stow'

    pr = J['meshes'][m.mi]['primitives'][m.pi]
    raw = {}
    for name, ai in pr['attributes'].items():
        raw[name] = m.P if name == 'POSITION' else (m.N if name == 'NORMAL' and m.N is not None else glbio.accessor(J, BIN, ai).astype(np.float64))

    new_nodes, meta = [], {}

    def add_node(name, ti, pose=None):
        """ti：Body_2 的三角形号；pose：(这条腿, 0 横梁 / 1 千斤顶)——节点摆成收起来的样子（只给预览用的 GLB）。返回 (中心, 大小)（原模型坐标、没挪的）"""
        tri = m.idx[ti]
        used = np.unique(tri.reshape(-1))
        remap = np.full(len(m.P), -1, np.int64)
        remap[used] = np.arange(len(used))
        pos = raw['POSITION'][used]
        lo, hi = pos.min(axis=0), pos.max(axis=0)
        ctr = (lo + hi) / 2
        acc = {}
        for k2 in sorted(raw.keys()):
            arr = raw[k2][used]
            if k2 == 'POSITION':
                arr = arr - ctr
            arr = np.ascontiguousarray(arr, dtype=np.float32)
            while len(BIN) % 4:
                BIN.append(0)
            J['bufferViews'].append({'buffer': 0, 'byteOffset': len(BIN), 'byteLength': arr.nbytes, 'target': 34962})
            BIN.extend(arr.tobytes())
            ad = {'bufferView': len(J['bufferViews']) - 1, 'componentType': 5126, 'count': int(arr.shape[0]),
                  'type': {2: 'VEC2', 3: 'VEC3', 4: 'VEC4'}[arr.shape[1]]}
            if k2 == 'POSITION':
                ad['min'] = [float(x) for x in arr.min(axis=0)]
                ad['max'] = [float(x) for x in arr.max(axis=0)]
            J['accessors'].append(ad)
            acc[k2] = len(J['accessors']) - 1
        ind = np.ascontiguousarray(remap[tri].reshape(-1), dtype=np.uint32)
        while len(BIN) % 4:
            BIN.append(0)
        J['bufferViews'].append({'buffer': 0, 'byteOffset': len(BIN), 'byteLength': ind.nbytes, 'target': 34963})
        BIN.extend(ind.tobytes())
        J['accessors'].append({'bufferView': len(J['bufferViews']) - 1, 'componentType': 5125, 'count': int(len(ind)), 'type': 'SCALAR'})
        prim = {'attributes': acc, 'indices': len(J['accessors']) - 1, 'mode': 4}
        if m.mat is not None:
            prim['material'] = m.mat
        J['meshes'].append({'name': name, 'primitives': [prim]})
        node = {'name': 'V_%s__%s' % (key, name), 'mesh': len(J['meshes']) - 1, 'translation': [float(x) for x in ctr]}
        if pose is not None:   # 收起来：网格不动，节点带转角（绕 Z 转 θ 的四元数）、平移到 收起后的中心
            it, kind = pose
            th = np.radians(sp['fold']) * it['side']
            node['rotation'] = [0.0, 0.0, float(np.sin(th / 2)), float(np.cos(th / 2))]
            node['translation'] = [float(x) for x in stow_pts(sp, ctr[None, :], it, kind)[0]]
        J['nodes'].append(node)
        new_nodes.append(len(J['nodes']) - 1)
        return ctr, hi - lo

    def r3(v):
        return [round(float(x), 3) for x in v]

    # 收起来的样子：每块的点（量整车大小、画预览）
    def legPts(j, kind, stowed):
        p = m.P[np.unique(m.idx[lab == 2 * j + kind].reshape(-1))]
        return stow_pts(sp, p, info[j], kind) if stowed else p

    if opt.get('preview'):
        preview(sp, ms, mi, lab, info, opt['preview'])
        print('只预览，没写文件')
        return

    for j, it in enumerate(info):
        for kind, tag in ((0, 'A'), (1, 'J')):
            name = 'Leg_%s%d' % (tag, j + 1)
            ti = np.nonzero(lab == 2 * j + kind)[0]
            c, s = add_node(name, ti, (it, kind) if stow else None)
            meta[name] = {'g': 'Leg', 'lg': j + 1, 'lk': 'a' if kind == 0 else 'j', 'c': r3(c), 's': r3(s), 'hp': r3(it['hinge'])}
    rest = np.nonzero(lab < 0)[0]
    c, s = add_node(sp['part'] + 'x', rest)
    meta[sp['part'] + 'x'] = {'g': 'Body', 'c': r3(c), 's': r3(s), 'rep': [sp['part']]}
    print('  %s → %sx：留 %d / %d 个三角形' % (sp['part'], sp['part'], len(rest), len(m.idx)))

    # 半挂车本身（不带支腿、不带发射架：发射箱 Gun_1 在原模型里是抬着的）
    pts = [mm.P[np.unique(mm.idx.reshape(-1))] for i, mm in enumerate(ms) if i != mi and len(mm.idx) and not glbio.part_name(mm.node).startswith('Gun')]
    pts.append(m.P[np.unique(m.idx[rest].reshape(-1))])
    Pall = np.concatenate(pts)
    lo, hi = Pall.min(axis=0), Pall.max(axis=0)
    w, h, ln = (round(float(v), 3) for v in hi - lo)
    L = np.concatenate([legPts(j, kind, True) for j in range(len(info)) for kind in (0, 1)])
    print('半挂车（不带支腿）宽 %.2f、高 %.2f、长 %.2f；支腿收起来宽 %.2f、最高 %.2f；放下宽 %.2f' % (
        w, h, ln, L[:, 0].max() - L[:, 0].min(), L[:, 1].max(),
        max(float(np.abs(legPts(j, kind, False)[:, 0]).max()) for j in range(len(info)) for kind in (0, 1)) * 2))

    gone = [m.ni]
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
    write_meta(key, meta, {'hull': [w, h, ln], 'w': w, 'h': h, 'len': ln})


def preview(sp, ms, mi, lab, info, out):
    """放下 / 收起两种样子，正视（车头前面看）、俯视、侧视（从右边看）各一张：横梁红、千斤顶蓝，别的灰"""
    from PIL import Image
    import zrender
    os.makedirs(out, exist_ok=True)
    m = ms[mi]
    sheets = []
    for stowed in (False, True):
        T_all, C_all = [], []
        for i, mm in enumerate(ms):
            if len(mm.idx) == 0:
                continue
            if i != mi:
                T_all.append(mm.P[mm.idx])
                C_all.append(np.tile(np.array((84, 86, 90), float), (len(mm.idx), 1)))
                continue
            T = mm.P[mm.idx].copy()
            C = np.tile(np.array((128, 130, 134), float), (len(mm.idx), 1))
            for j, it in enumerate(info):
                for kind, col in ((0, (220, 60, 50)), (1, (60, 110, 230))):
                    k = lab == 2 * j + kind
                    if stowed:
                        T[k] = stow_pts(sp, T[k].reshape(-1, 3), it, kind).reshape(-1, 3, 3)
                    C[k] = col
            T_all.append(T)
            C_all.append(C)
        T, C = np.concatenate(T_all), np.concatenate(C_all)
        tag = 'stow' if stowed else 'deploy'
        for v, box in (('front', [-9, 0, -16, 9, 12, -2]), ('top', [-9, -1, -16, 9, 12, 16]), ('side', [-9, 0, -16, 9, 12, 16]), ('back', [-9, 0, 2, 9, 12, 16])):
            img, _, info2 = zrender.raster(T, C, v, 30 if v != 'top' else 22, box, True)
            im = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))
            p = os.path.join(out, '%s_%s.png' % (tag, v))
            im.save(p)
            sheets.append(p)
    print('预览：' + '、'.join(sheets))


ENTRY = r' = \{ [^{}]*(?:\{[^{}]*\}[^{}]*)*\}, '
GEN = r'(?:Body_\d+x|Leg_[AJ]\d+)'


def write_meta(key, meta, top):
    """ImportedMeta 里这个模型那一行：去掉上次切出来的块，新块加在 parts 最前面；hull / w / h / len 改成这次量的（原块的元数据留着）"""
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
    pre = ''.join('%s = %s, ' % (f, lua(top[f])) for f in sorted(top))
    head = re.sub(r'(credit = "[^"]*", )', lambda mm: mm.group(1) + pre, head, count=1)
    lines[k] = head + add + tail
    open(META, 'w', encoding='utf-8').write('\n'.join(lines))
    print('写好了 %s：%s 加了 %d 块（%s）' % (os.path.relpath(META, ROOT), key, len(meta), '、'.join(sorted(top))))


if __name__ == '__main__':
    main()
