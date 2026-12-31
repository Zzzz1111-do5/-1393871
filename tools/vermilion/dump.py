# 《赤桥雪谷》第一步（要 Blender 的 bpy 模块）：把 codex 的源文件取成中间文件，build.py 再从中间文件生成游戏里的数据和模型。
#   python3 -I tools/vermilion/dump.py <bpy 所在的 site 目录> <VermilionPass_Studio.blend> <VermilionPass.rbxmx> <中间文件目录>
#   源文件在 maps/VermilionPass/（codex 提交 2999f2c1，12-27 从 claude/keen-heisenberg-6zzaoc 合进来的；老的检出里没有就这样取），
#     git archive 2999f2c1 maps/VermilionPass | tar -x -C <目录>，再 python3 <目录>/maps/VermilionPass/get_map.py all --offline 拼回来。
#   bpy：pip install --target <site 目录> bpy（Blender 的 Python 模块；文件是 Blender 4.3 存的，bpy 5.x 能开）。
#   取出来的东西（都在美术场景「01 | Alpine art」里；「02 | Roblox layout」是 codex 的 Roblox 版读回来的，不用）：
#   · valley_h2.npy：谷地 2 米一格的高程（2001 × 2001；4 米一格的地块线性补到 2 米——codex 的 2 米地块和 4 米地块接缝上本来就是这么对的）
#   · range_N/S/E/W.npz：四块雪山（张量网格：xs、ys、Z）；img_ground.png：内嵌的 4096² 地表图（小地图就用它）
#   · struct.json / struct.npz：建筑、桥、掩体……每件的三角形（世界坐标）、每个角的法线、每片的材质槽
#   · lib.json / lib.npz：树、岩石的原型（14 号集合；树另外用「减面」修改器出两档：1300 片、420 片上下）
#   · scat_<名字>.npy：树 / 岩石的散布表（位置、size_m、direction）；materials.json：材质名 → 底色；markers.json：据点、出生点、相机、太阳
#   · parts.json / codex_m.npy：codex 的 Roblox 版（.rbxmx）里的零件（碰撞体照它）、地形材质图（3200 × 3200，1.25 米一格）
#   只读这两个文件，不执行里面的任何脚本（.blend 用 use_scripts=False 打开；.rbxmx 当 XML 解析）
import sys, os, json
sys.path.insert(0, sys.argv[1])
import bpy, bmesh
import numpy as np
blend, rbxmx, out = sys.argv[2], sys.argv[3], sys.argv[4]
os.makedirs(out, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=blend, load_ui=False, use_scripts=False)
s = bpy.data.scenes['01 | Alpine art']
col = {c.name[:2]: c for c in s.collection.children}

def lin2srgb(c):
    return 12.92 * c if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055

# ---- materials
mats = {}
for m in bpy.data.materials:
    if m.name.startswith('RB '): continue
    d = {'col': [lin2srgb(v) for v in m.diffuse_color[:3]], 'rough': 0.8, 'metal': 0.0, 'emit': 0.0}
    if m.node_tree:
        b = next((n for n in m.node_tree.nodes if n.bl_idname == 'ShaderNodeBsdfPrincipled'), None)
        if b:
            d['col'] = [lin2srgb(v) for v in b.inputs['Base Color'].default_value[:3]]
            d['rough'] = float(b.inputs['Roughness'].default_value); d['metal'] = float(b.inputs['Metallic'].default_value)
            d['emit'] = float(b.inputs['Emission Strength'].default_value)
            d['emitcol'] = [lin2srgb(v) for v in b.inputs['Emission Color'].default_value[:3]]
    mats[m.name] = d
json.dump(mats, open(os.path.join(out, 'materials.json'), 'w'), indent=1, ensure_ascii=False)

# ---- node trees of the three big procedural materials (for reference)
def dump_tree(m):
    nt = m.node_tree; nodes = []
    for n in nt.nodes:
        d = {'type': n.bl_idname, 'name': n.name, 'in': {}, 'props': {}}
        for i in n.inputs:
            v = None
            if hasattr(i, 'default_value'):
                try: v = list(i.default_value)
                except TypeError: v = i.default_value
            d['in'][i.name + ('#' + i.identifier if i.identifier != i.name else '')] = {'v': v, 'from': [l.from_node.name + ':' + l.from_socket.name for l in i.links]}
        for p in ('operation', 'blend_type', 'interpolation', 'noise_dimensions', 'use_clamp', 'data_type'):
            if hasattr(n, p): d['props'][p] = str(getattr(n, p))
        if n.bl_idname == 'ShaderNodeValToRGB':
            d['ramp'] = {'interp': n.color_ramp.interpolation, 'el': [(e.position, [lin2srgb(c) for c in e.color[:3]] + [e.color[3]]) for e in n.color_ramp.elements]}
        if n.bl_idname == 'ShaderNodeTexImage' and n.image: d['image'] = n.image.name
        nodes.append(d)
    return nodes
trees = {}
for nm in ('01  |  Pastures • roads • limestone', '02  |  Dolomite • wind-scoured snow', '03  |  Glacial jade • ripples', 'bone  |  Concrete'):
    trees[nm] = dump_tree(bpy.data.materials[nm])
w = bpy.data.worlds['Alpine air | Clouds']
trees['WORLD'] = dump_tree(w)
json.dump(trees, open(os.path.join(out, 'nodetrees.json'), 'w'), indent=1, ensure_ascii=False, default=str)

# ---- range grids (tensor grids)
for o in col['02'].objects:
    me = o.data; n = len(me.vertices)
    a = np.empty(n * 3, dtype=np.float32); me.vertices.foreach_get('co', a); a = a.reshape(n, 3).astype(np.float64)
    M = np.array(o.matrix_world); a = a @ M[:3, :3].T + M[:3, 3]
    xs = np.unique(np.round(a[:, 0], 3)); ys = np.unique(np.round(a[:, 1], 3))
    assert len(xs) * len(ys) == n, (o.name, len(xs), len(ys), n)
    ix = np.searchsorted(xs, np.round(a[:, 0], 3)); iy = np.searchsorted(ys, np.round(a[:, 1], 3))
    Z = np.full((len(ys), len(xs)), np.nan); Z[iy, ix] = a[:, 2]
    assert not np.isnan(Z).any()
    key = o.name.split('|')[1].strip()
    np.savez_compressed(os.path.join(out, 'range_' + key + '.npz'), xs=xs, ys=ys, Z=Z.astype(np.float32))
    print('range', key, Z.shape, 'z', Z.min(), Z.max())

# ---- meshes: triangle soup with per-corner normals and per-triangle material
def soup(o, world=True, mesh=None):
    me = mesh or o.data
    me.calc_loop_triangles()
    nl = len(me.loops); nt = len(me.loop_triangles)
    co = np.empty(len(me.vertices) * 3, dtype=np.float32); me.vertices.foreach_get('co', co); co = co.reshape(-1, 3).astype(np.float64)
    lv = np.empty(nl, dtype=np.int32); me.loops.foreach_get('vertex_index', lv)
    tl = np.empty(nt * 3, dtype=np.int32); me.loop_triangles.foreach_get('loops', tl)
    tm = np.empty(nt, dtype=np.int32); me.loop_triangles.foreach_get('material_index', tm)
    cn = np.empty(nl * 3, dtype=np.float32); me.corner_normals.foreach_get('vector', cn); cn = cn.reshape(-1, 3).astype(np.float64)
    P = co[lv[tl]]; N = cn[tl]
    if world:
        M = np.array(o.matrix_world)
        P = P @ M[:3, :3].T + M[:3, 3]
        R = np.linalg.inv(M[:3, :3]).T
        N = N @ R.T; N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-12)
    names = [m.name if m else '' for m in me.materials]
    return P.astype(np.float32).reshape(nt, 3, 3), N.astype(np.float32).reshape(nt, 3, 3), tm, names

struct = {}
CO = {'04': 'bridge', '05': 'town', '06': 'works', '07': 'farm', '08': 'road', '09': 'cover', '10': 'depot', '11': 'flag'}
arrs = {}
for key, kind in CO.items():
    for o in sorted(col[key].objects, key=lambda o: o.name):
        P, N, tm, names = soup(o)
        idx = len(struct)
        struct[o.name] = {'kind': kind, 'i': idx, 'mats': names, 'tris': int(len(tm))}
        arrs['P%d' % idx] = P; arrs['N%d' % idx] = N; arrs['M%d' % idx] = tm.astype(np.uint8)
np.savez_compressed(os.path.join(out, 'struct.npz'), **arrs)
json.dump(struct, open(os.path.join(out, 'struct.json'), 'w'), indent=1, ensure_ascii=False)
print('structures', len(struct), 'tris', sum(v['tris'] for v in struct.values()))

# ---- library (local coordinates) + decimated tree LODs
lib = {}; arrs = {}
def add(name, P, N, tm, names):
    idx = len(lib)
    lib[name] = {'i': idx, 'mats': names, 'tris': int(len(tm))}
    arrs['P%d' % idx] = P; arrs['N%d' % idx] = N; arrs['M%d' % idx] = tm.astype(np.uint8)
for o in sorted(col['14'].objects, key=lambda o: o.name):
    P, N, tm, names = soup(o, world=False)
    add(o.name, P, N, tm, names)
    if 'viewport' in o.name or o.name.startswith('Dolomite'): continue
    # decimated copies of the full tree: target about 1200 and 420 triangles
    for tag, target in (('lodA', 1300), ('lodB', 420)):
        me2 = o.data.copy()
        bm = bmesh.new(); bm.from_mesh(me2); bmesh.ops.triangulate(bm, faces=bm.faces[:]); bm.to_mesh(me2); bm.free()
        o2 = bpy.data.objects.new('tmp', me2); s.collection.objects.link(o2)
        md = o2.modifiers.new('d', 'DECIMATE'); md.decimate_type = 'COLLAPSE'; md.ratio = min(1.0, target / max(1, len(me2.polygons)))
        dg = bpy.context.evaluated_depsgraph_get(); ev = o2.evaluated_get(dg); me3 = bpy.data.meshes.new_from_object(ev)
        P2, N2, tm2, names2 = soup(o2, world=False, mesh=me3)
        add(o.name + ' · ' + tag, P2, N2, tm2, names2)
        bpy.data.objects.remove(o2); bpy.data.meshes.remove(me2); bpy.data.meshes.remove(me3)
np.savez_compressed(os.path.join(out, 'lib.npz'), **arrs)
json.dump(lib, open(os.path.join(out, 'lib.json'), 'w'), indent=1, ensure_ascii=False)
for k, v in lib.items(): print('lib %-34s tris %5d mats %s' % (k, v['tris'], [m.split('|')[0].strip() for m in v['mats']]))

# ---- markers, sun, cameras
mk = {}
for o in col['00'].objects:
    M = o.matrix_world
    d = {'type': o.type, 'loc': list(M.translation), 'rot': list(M.to_euler())}
    if o.type == 'CAMERA': d['lens'] = o.data.lens; d['sensor'] = o.data.sensor_width; d['ortho'] = o.data.type == 'ORTHO'; d['ortho_scale'] = o.data.ortho_scale
    if o.type == 'LIGHT':
        d['dir'] = list(M.to_3x3() @ __import__('mathutils').Vector((0, 0, -1))); d['color'] = list(o.data.color); d['energy'] = o.data.energy; d['angle'] = o.data.angle
    mk[o.name] = d
json.dump(mk, open(os.path.join(out, 'markers.json'), 'w'), indent=1, ensure_ascii=False)
print('markers', list(mk))
print('render', s.render.resolution_x, s.render.resolution_y, s.view_settings.view_transform, s.view_settings.look, s.view_settings.exposure, s.view_settings.gamma)

# ---- 谷地高程（2 米一格）
N = 2001
Hh = np.full((N, N), np.nan)
tiles = []
for o in col['01'].objects:
    n = len(o.data.vertices)
    a = np.empty(n * 3, dtype=np.float32); o.data.vertices.foreach_get('co', a); a = a.reshape(n, 3).astype(np.float64)
    side = int(round(n ** 0.5)); pitch = 400.0 / (side - 1)
    x0 = a[:, 0].min(); y0 = a[:, 1].min()
    g = np.full((side, side), np.nan)
    ix = np.rint((a[:, 0] - x0) / pitch).astype(int); iy = np.rint((a[:, 1] - y0) / pitch).astype(int)
    assert np.abs((a[:, 0] - x0) / pitch - ix).max() < 1e-3 and np.abs((a[:, 1] - y0) / pitch - iy).max() < 1e-3
    g[iy, ix] = a[:, 2]
    assert not np.isnan(g).any()
    tiles.append((x0, y0, pitch, g))
for x0, y0, pitch, g in sorted(tiles, key=lambda t: -t[2]):          # 先铺 4 米的（补到 2 米），再盖上 2 米的
    bx = int(round((x0 + 2000) / 2)); by = int(round((y0 + 2000) / 2))
    if pitch == 4.0:
        up = np.empty((201, 201))
        up[::2, ::2] = g
        up[::2, 1::2] = 0.5 * (g[:, :-1] + g[:, 1:])
        up[1::2, :] = 0.5 * (up[:-2:2, :] + up[2::2, :])
    else:
        assert pitch == 2.0
        up = g
    Hh[by:by + 201, bx:bx + 201] = up
assert not np.isnan(Hh).any()
np.save(os.path.join(out, 'valley_h2.npy'), Hh.astype(np.float32))
print('valley', Hh.shape, Hh.min(), Hh.max())

# ---- 内嵌的地表图
for im in bpy.data.images:
    if im.name.startswith('Valley') and im.packed_file:
        open(os.path.join(out, 'img_ground.png'), 'wb').write(im.packed_file.data)
        print('ground image', im.size[:])

# ---- 散布表
scat = {}
for key in ('12', '13'):
    for o in col[key].objects:
        n = len(o.data.vertices)
        p = np.empty(n * 3, dtype=np.float32); o.data.vertices.foreach_get('co', p); p = p.reshape(n, 3).astype(np.float64)
        M = np.array(o.matrix_world); p = p @ M[:3, :3].T + M[:3, 3]
        sz = np.empty(n * 3, dtype=np.float32); o.data.attributes['size_m'].data.foreach_get('vector', sz)
        dr = np.empty(n * 3, dtype=np.float32); o.data.attributes['direction'].data.foreach_get('vector', dr)
        nm = o.name.split('|')[0].strip()
        scat[nm] = n
        np.save(os.path.join(out, 'scat_' + nm.replace(' ', '_') + '.npy'), np.c_[p, sz.reshape(n, 3), dr.reshape(n, 3)].astype(np.float32))
json.dump(scat, open(os.path.join(out, 'scatter.json'), 'w'), indent=1)
print('scatter', sum(scat.values()))

# ---- codex 的 Roblox 版：零件、地形材质图（纯 XML 解析）
import xml.etree.ElementTree as ET
parts = []; tiles_ = []
stack = []
for ev, el in ET.iterparse(rbxmx, events=('start', 'end')):
    if el.tag == 'Item':
        if ev == 'start': stack.append({'class': el.get('class'), 'name': None})
        else:
            stack.pop(); el.clear()
    elif el.tag == 'Properties' and ev == 'end':
        it = stack[-1]; P = {}
        for ch in el:
            nm = ch.get('name')
            if ch.tag in ('string', 'ProtectedString'): P[nm] = ch.text or ''
            elif ch.tag == 'bool': P[nm] = (ch.text == 'true')
            elif ch.tag in ('float', 'double'): P[nm] = float(ch.text)
            elif ch.tag in ('int', 'int64', 'token', 'Color3uint8'): P[nm] = int(ch.text)
            elif ch.tag == 'Vector3': P[nm] = [float(ch.find(a).text) for a in 'XYZ']
            elif ch.tag == 'CoordinateFrame': P[nm] = [float(ch.find(a).text) for a in ('X', 'Y', 'Z', 'R00', 'R01', 'R02', 'R10', 'R11', 'R12', 'R20', 'R21', 'R22')]
        it['name'] = P.get('Name')
        path = [d['name'] for d in stack[:-1]]
        cls = it['class']
        if cls in ('Part', 'WedgePart', 'SpawnLocation'):
            parts.append({'cls': cls, 'path': path[1:], 'name': it['name'], 'cf': P.get('CFrame'), 'size': P.get('size'), 'col': P.get('Color3uint8'), 'mat': P.get('Material'),
                          'cc': P.get('CanCollide', True), 'tr': P.get('Transparency', 0), 'shape': P.get('shape')})
        elif cls == 'StringValue':
            tiles_.append((it['name'], P.get('Value', '')))
        el.clear()
json.dump(parts, open(os.path.join(out, 'parts.json'), 'w'))
alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_'
lut = np.full(256, -1, dtype=np.int32)
for i, c in enumerate(alphabet): lut[ord(c)] = i
Mc = np.zeros((3200, 3200), dtype=np.uint8)
for name, val in tiles_:
    t = int(name[1:]); tz, tx = divmod(t, 50)
    v = lut[np.frombuffer(val.encode('ascii'), dtype=np.uint8)].reshape(-1, 3)
    q = v[:, 0] * 4096 + v[:, 1] * 64 + v[:, 2]
    Mc[tz * 64:(tz + 1) * 64, tx * 64:(tx + 1) * 64] = (q % 32).astype(np.uint8).reshape(64, 64)
np.save(os.path.join(out, 'codex_m.npy'), Mc)
print('codex parts', len(parts), 'terrain tiles', len(tiles_))
