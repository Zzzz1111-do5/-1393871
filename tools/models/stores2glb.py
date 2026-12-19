# 机载弹药的真 3D 模型（用户 12-01 晚「挂弹和发射导弹和观察导弹视角……主要在视觉效果上」跟战雷区别很大）
#   挂载表的写实小图（tools/models/storepics_blender.py）本来就是按真弹尺寸程序化建的模（回转体、弹翼、色带、导引头玻璃罩……，
#   不是网上的模型）——这里拿同一套建模导出成 Studio「导入 3D」用的 models/stores/stores.glb，游戏里挂在飞机上的、飞出去的、
#   导弹视角里看到的、整备编辑器里的弹都换成它（WeaponModels.lua；没导入照旧零件拼）。
#   用法（要 Blender 的 Python 模块 bpy）：<装了 bpy 的 python> tools/models/stores2glb.py [输出目录，默认 models/stores] [only=aim9l,r73]
#   以后加新弹（12-19 GBU-10 / GBU-27）：only=gbu10,gbu27 name=stores_f117 merge=1——只做这几枚、另存 models/stores/stores_f117.glb、
#     并进 StoreMeta.lua（原来那些型号的行不动：整包重做的话 Blender 版本一变块名可能对不上，没重导 stores.glb 的就全退回零件拼）
#   每枚弹按材质分几块 MeshPart：X_<型号>__<材质>_<号>（开服时 Imports.lua 收进 ReplicatedStorage.Imported.Stores.<型号>），
#   同一枚弹各块相对弹体中心的位置、颜色、Roblox 材质写进 src/ReplicatedStorage/StoreMeta.lua（导入的网格没有颜色：游戏里照表上色）。
#   坐标同 tools/models/wpn2glb.py：包围盒中心为原点、弹头朝 −Z、+Y 朝上（挂架那边），真实尺寸 1 米 = 2.8 格；
#   Roblox 导入时把网格转半圈，游戏里乘 TURN 补回（WeaponModels）。
#   比挂载表的小图省：回转体一圈 32 段（小图 72 段），弹翼按真厚度的 1.5 倍（太薄远处看不见）
import json, math, os, struct, sys

import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
args = [a for a in sys.argv[1:] if a != '--']
OUTDIR = next((a for a in args if '=' not in a), os.path.join(ROOT, 'models', 'stores'))
OPT = dict(a.split('=', 1) for a in args if '=' in a)
ONLY = set(OPT['only'].split(',')) if OPT.get('only') else None
SEG = int(OPT.get('seg', 32))
S = 2.8

# 读 storepics_blender.py 的建模部分（不跑最后的 main()：那是渲染）
src = open(os.path.join(HERE, 'storepics_blender.py'), encoding='utf-8').read()
src = src[:src.rindex('\nmain()')]
sys.argv = ['stores2glb', '--', '/tmp/storepics_unused', 'fint=%s' % OPT.get('fint', '1.5')]
G = {'__name__': 'storepics'}
exec(compile(src, 'storepics_blender.py', 'exec'), G)

# 记下每种材质的 sRGB 颜色、金属度（mat 是建模时调的：游戏里按名字上色）
MATINFO = {}
_mat = G['mat']


def mat_rec(name, col, metal=0.0, rough=0.5, coat=0.0, emit=None):
    m = _mat(name, col, metal, rough, coat, emit)
    MATINFO[m.name] = (tuple(col), metal, rough, coat)
    return m


G['mat'] = mat_rec
_lathe = G['lathe']


def lathe_lo(prof, m, seg=72, **kw):
    return _lathe(prof, m, seg=min(seg, SEG), **kw)


G['lathe'] = lathe_lo
for nm in ('band', 'ring', 'cyl_x', 'missile', 'bomb', 'jdam_kit', 'paveway', 'pod', 'tank', 'grid_fins'):
    pass   # 这些都通过 G 里的 lathe / mat 调：exec 出来的函数按全局名字找，换掉 G 里的就生效


def srgb_desat(col, metal):
    if metal >= 0.5:
        return tuple(int(round(v)) for v in col[:3])
    d = G['desat'](col)   # 同小图：不是金属的稍微去一点饱和（sRGB 0～255）
    return tuple(int(round(max(0, min(255, v)))) for v in d[:3])


def rbx_mat(name, metal, coat):
    if name in ('IrDome', 'TvGlass', 'LaserGlass'):
        return 'Glass'
    if metal >= 0.5:
        return 'Metal'
    return 'SmoothPlastic'


def lin(c):
    return [((v / 255.0) / 12.92 if v / 255.0 <= 0.04045 else ((v / 255.0 + 0.055) / 1.055) ** 2.4) for v in c[:3]]


# 弹体坐标：Blender 里弹轴 +X（弹头在 +X）、+Z 朝上 → 游戏弹体系 X = −y、Y = z、Z = −x（弹头朝 −Z；行列式 +1，不镜像）
def to_store(v):
    return (-v[1], v[2], -v[0])


def build(key, fn):
    G['reset']()
    G['init_mats']()
    fn()
    dg = bpy.context.evaluated_depsgraph_get()
    groups = {}
    for ob in list(G['CREATED']):
        if ob.type != 'MESH':
            continue
        ev = ob.evaluated_get(dg)
        me = ev.to_mesh()
        me.calc_loop_triangles()
        mw = ob.matrix_world
        rot = mw.to_3x3().inverted().transposed()
        cn = me.corner_normals if hasattr(me, 'corner_normals') else None
        for tri in me.loop_triangles:
            mi = tri.material_index
            m = ob.material_slots[mi].material if mi < len(ob.material_slots) else (ob.material_slots[0].material if ob.material_slots else None)
            mname = m.name.split('.')[0] if m else 'Body'
            g = groups.setdefault(mname, {'p': [], 'n': []})
            for li in tri.loops:
                vi = me.loops[li].vertex_index
                p = mw @ me.vertices[vi].co
                n = (rot @ (cn[li].vector if cn else me.vertices[vi].normal)).normalized()
                g['p'].append((p.x, p.y, p.z))
                g['n'].append((n.x, n.y, n.z))
        ev.to_mesh_clear()
    allp = [p for g in groups.values() for p in g['p']]
    if not allp:
        return None
    lo = [min(p[i] for p in allp) for i in range(3)]
    hi = [max(p[i] for p in allp) for i in range(3)]
    c = [(lo[i] + hi[i]) / 2 for i in range(3)]
    parts = []
    for mname, g in sorted(groups.items()):
        P = [to_store(((p[0] - c[0]) * S, (p[1] - c[1]) * S, (p[2] - c[2]) * S)) for p in g['p']]
        N = [to_store(n) for n in g['n']]
        plo = [min(p[i] for p in P) for i in range(3)]
        phi = [max(p[i] for p in P) for i in range(3)]
        o = [(plo[i] + phi[i]) / 2 for i in range(3)]
        col, metal, rough, coat = MATINFO.get(mname, ((200, 200, 200), 0.0, 0.5, 0.0))
        parts.append({'name': mname, 'P': P, 'N': N, 'o': o, 'size': [phi[i] - plo[i] for i in range(3)],
                      'col': srgb_desat(col, metal), 'lin': lin(srgb_desat(col, metal)), 'metal': metal, 'rough': rough,
                      'rmat': rbx_mat(mname, metal, coat)})
    L = (hi[0] - lo[0]) * S
    return {'L': L, 'd': max(hi[1] - lo[1], hi[2] - lo[2]) * S, 'parts': parts}


def write_glb(stores, path):
    out = {'asset': {'version': '2.0', 'generator': 'RobloxTotalBattlefield stores2glb.py'}, 'scene': 0,
           'scenes': [{'name': 'X_stores', 'nodes': [0]}], 'nodes': [{'name': 'X_stores', 'children': []}],
           'meshes': [], 'accessors': [], 'bufferViews': [], 'buffers': [], 'materials': []}
    blob = bytearray()

    def view(data, target):
        while len(blob) % 4:
            blob.append(0)
        o = len(blob)
        blob.extend(data)
        out['bufferViews'].append({'buffer': 0, 'byteOffset': o, 'byteLength': len(data), 'target': target})
        return len(out['bufferViews']) - 1

    def acc_vec3(vals, minmax):
        data = b''.join(struct.pack('<3f', *v) for v in vals)
        a = {'bufferView': view(data, 34962), 'componentType': 5126, 'count': len(vals), 'type': 'VEC3'}
        if minmax:
            a['min'] = [min(v[i] for v in vals) for i in range(3)]
            a['max'] = [max(v[i] for v in vals) for i in range(3)]
        out['accessors'].append(a)
        return len(out['accessors']) - 1

    def acc_list(ix):
        data = b''.join(struct.pack('<I', i) for i in ix)
        out['accessors'].append({'bufferView': view(data, 34963), 'componentType': 5125, 'count': len(ix), 'type': 'SCALAR'})
        return len(out['accessors']) - 1

    col = 0
    for key in sorted(stores):
        st = stores[key]
        for i, p in enumerate(st['parts']):
            nm = 'X_%s__%s_%d' % (key, p['name'], i + 1)
            p['node'] = nm
            out['materials'].append({'name': nm, 'pbrMetallicRoughness': {'baseColorFactor': p['lin'] + [1.0],
                                     'metallicFactor': min(0.3, p['metal']), 'roughnessFactor': max(0.45, p['rough'])}})
            # 同一个位置、同一个法线的顶点合成一个（索引三角形：文件小两三倍）
            uniq, P2, N2, idx = {}, [], [], []
            for pv, nv in zip(p['P'], p['N']):
                kk = (round(pv[0], 5), round(pv[1], 5), round(pv[2], 5), round(nv[0], 3), round(nv[1], 3), round(nv[2], 3))
                j = uniq.get(kk)
                if j is None:
                    j = len(P2)
                    uniq[kk] = j
                    P2.append(pv)
                    N2.append(nv)
                idx.append(j)
            prim = {'attributes': {'POSITION': acc_vec3(P2, True), 'NORMAL': acc_vec3(N2, False)},
                    'indices': acc_list(idx), 'material': len(out['materials']) - 1}
            out['meshes'].append({'name': nm, 'primitives': [prim]})
            # 在 Studio 里一字排开（一枚弹一格、同一枚的几块叠在一起：位置照各块在弹体里的位置）
            out['nodes'].append({'name': nm, 'mesh': len(out['meshes']) - 1, 'translation': [col * 6.0, 0, 0]})
            out['nodes'][0]['children'].append(len(out['nodes']) - 1)
        col += 1
    out['buffers'].append({'byteLength': len(blob)})
    js = json.dumps(out, separators=(',', ':')).encode()
    while len(js) % 4:
        js += b' '
    while len(blob) % 4:
        blob.append(0)
    with open(path, 'wb') as f:
        f.write(struct.pack('<III', 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(blob)))
        f.write(struct.pack('<II', len(js), 0x4E4F534A))
        f.write(js)
        f.write(struct.pack('<II', len(blob), 0x004E4942))
        f.write(blob)


def write_meta(stores, path):
    with open(path, 'w', encoding='utf-8') as f:
        f.write('-- 机载弹药的真 3D 模型的上色、摆法（tools/models/stores2glb.py 生成，别手改）：models/stores/stores.glb 导入以后，\n')
        f.write('--   Imports.lua 把 X_<型号>__<块> 收进 ReplicatedStorage.Imported.Stores.<型号>；WeaponModels 按这张表把各块摆回弹体里、上色。\n')
        f.write('--   L 弹长、d 最粗处（格，真实尺寸）；parts 每块：n 块名（MeshPart 的名字去掉前缀）、o 这块的中心（弹体系：弹头 −Z、+Y 朝上）、\n')
        f.write('--   c 颜色（sRGB）、m Roblox 材质\n')
        f.write('return {\n')
        for key in sorted(stores):
            st = stores[key]
            parts = ', '.join('{ n = "%s", o = { %.3f, %.3f, %.3f }, c = { %d, %d, %d }, m = "%s" }'
                              % (p['node'].split('__', 1)[1], p['o'][0], p['o'][1], p['o'][2], p['col'][0], p['col'][1], p['col'][2], p['rmat'])
                              for p in st['parts'])
            f.write('  %s = { L = %.3f, d = %.3f, parts = { %s } },\n' % (key, st['L'], st['d'], parts))
        f.write('}\n')


def main():
    os.makedirs(OUTDIR, exist_ok=True)
    stores = {}
    for key, fn in G['ITEMS'].items():
        if ONLY and key not in ONLY:
            continue
        st = build(key, fn)
        if not st:
            print('跳过', key)
            continue
        stores[key] = st
        ntri = sum(len(p['P']) // 3 for p in st['parts'])
        print('%-8s 长 %.2f 格、%d 块、%d 个三角形' % (key, st['L'], len(st['parts']), ntri))
    glb = os.path.join(OUTDIR, OPT.get('name', 'stores') + '.glb')
    write_glb(stores, glb)
    meta = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'StoreMeta.lua')
    if OPT.get('merge'):   # 只加这几枚（only=…）：并进原来的表——别的型号那几行原样留着（它们的模型在 stores.glb 里，不用重导）
        import re
        old = open(meta, encoding='utf-8').read()
        tmp = meta + '.tmp'
        write_meta(stores, tmp)
        new = [ln for ln in open(tmp, encoding='utf-8').read().split('\n') if re.match(r'  [a-z0-9_]+ = \{ L = ', ln)]
        os.remove(tmp)
        keep = [ln for ln in old.split('\n') if not any(ln.startswith('  %s = { L = ' % k) for k in stores)]
        rows = sorted([ln for ln in keep if re.match(r'  [a-z0-9_]+ = \{ L = ', ln)] + new)
        head = [ln for ln in keep[:keep.index('return {') + 1]]
        open(meta, 'w', encoding='utf-8').write('\n'.join(head + rows + ['}', '']))
    else:
        write_meta(stores, meta)
    print('→ %s（%.1f MB，%d 枚）' % (glb, os.path.getsize(glb) / 1e6, len(stores)))
    print('→ %s' % meta)


main()
