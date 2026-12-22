# 界面图烘成图集（用户 11-30「进了游戏，那个科技树里面载具图片显示不出来」）
#   科技树 / 机库的写实车图（VehPics）、弹药栏的写实弹种图（AmmoPics，彩色 + 去色、2 倍 + 1 倍）、驾驶界面的图标（HudIcons）原来都是
#   客户端用 EditableImage 一张张现解的——上线的游戏里 EditableImage 要账号实名 + 游戏设置 → 安全里开「允许网格 / 图像 API」，
#   客户端还有内存上限（Studio 都不管），画不出来就是空的 / 紫黑块。同小地图（tools/snow/minimap.py）：
#   这里把三套图全解开，拼成几张 1024² 的图集（Roblox 上传图片最大 1024²），各贴在一块薄片上写进 models/ui/picatlas.glb
#   （块叫 N_uiatlas<k>__Body，Studio「导入 3D」时贴图上传成普通图片，Imports.lua 收进 Imported.Scenery），
#   位置表写进 src/ReplicatedStorage/PicAtlas.lua；客户端 HudArt.lua 导入了就用 ImageLabel 的 Image + ImageRectOffset / ImageRectSize 显示，不用 EditableImage。
#   平铺用的（夜视的扫描线 scanTex、噪点 noiseTex：ScaleType.Tile 不认 ImageRect）各自单独一张贴图。
#   每张图四周外扩 2 像素边缘色（缩小显示时双线性插值不混进隔壁的图）
#   位置表的记号（12-01 夜）：每次重排，各幅图在图集里的位置都会变——地点里要是还留着上一版导入的图集，照新位置表截出来的就是别的图。
#   位置表里记一个 sig（位置表内容的摘要），图集里多放一小块 N_uiatlassig<sig>__Body；客户端（HudArt.lua）找不到这一块就当图集没导入、提示重导
#   重新生成（改了 VehPics / AmmoPics / HudIcons 以后要重跑、重导）：python3 -I tools/models/picatlas.py [预览目录]
import sys, os, re, json, struct, io, base64, hashlib
import numpy as np
from PIL import Image

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
RS = os.path.join(ROOT, 'src', 'ReplicatedStorage')
OUT_GLB = os.path.join(ROOT, 'models', 'ui', 'picatlas.glb')
OUT_LUA = os.path.join(RS, 'PicAtlas.lua')
PREV = sys.argv[1] if len(sys.argv) > 1 else None
SHEET = 1024
PAD = 2
TILE = {'scanTex', 'noiseTex'}   # 平铺用的：单独一张


def fields(body):
    """{ w = 92, h = 40, f = "r", p = "...", d = "..." } 的里面 → dict"""
    out = {}
    for k, v in re.findall(r'(\w+) = ("[^"]*"|-?\d+)', body):
        out[k] = v[1:-1] if v.startswith('"') else int(v)
    return out


def section(src, name, indent):
    """一个子表（pics = { … }）里每一行 名字 = { … } → { 名字: dict }"""
    i = src.index('\n%s%s = {' % (' ' * indent, name))
    j = src.index('\n%s},' % (' ' * indent), i)
    out = {}
    for nm, body in re.findall(r'\n%s([A-Za-z0-9_]+) = \{ (.*?) \},?(?=\n)' % (' ' * (indent + 2)), src[i:j + 1]):
        out[nm] = fields(body)
    return out


def hud_icons():
    src = open(os.path.join(RS, 'HudIcons.lua'), encoding='utf-8').read()
    out = {}
    for nm, body in re.findall(r'\n  ([A-Za-z0-9_]+) = \{ (.*?) \},?(?=\n)', src):
        out[nm] = fields(body)
    return out


def dec_hud(t):
    w, h, raw = t['w'], t['h'], base64.b64decode(t['d'])
    img = np.zeros((w * h, 4), np.uint8)
    o, i, n = 0, 0, len(raw)
    la = t['f'] == 'la'
    while i < n:
        b = raw[i]
        if b == 0:
            o += raw[i + 1]
            i += 2
            continue
        if la:
            l, a = (b // 16) * 17, (b % 16) * 17
        else:
            l, a = 255, b
        img[o] = (l, l, l, a)
        o += 1
        i += 1
    return img.reshape(h, w, 4)


def dec_pal(t, W, H, gray=False):
    """VehPics / AmmoPics：调色板 + 透明串（+ AmmoPics 的 255 重复码），同 HudArt.lua picPixels"""
    pal = np.frombuffer(base64.b64decode(t['p']), np.uint8).reshape(-1, 4).astype(np.int32)
    if gray:
        l = np.floor(pal[:, 0] * 0.299 + pal[:, 1] * 0.587 + pal[:, 2] * 0.114 + 0.5).astype(np.int32)
        pal = np.stack([l, l, l, pal[:, 3]], 1)
    raw = base64.b64decode(t['d'])
    rle = t.get('f') == 'r'
    img = np.zeros((W * H, 4), np.uint8)
    o, i, n = 0, 0, len(raw)
    while i < n:
        b = raw[i]
        if b == 0:
            o += raw[i + 1]
            i += 2
        elif rle and b == 255:
            k = raw[i + 1]
            img[o:o + k] = img[o - 1]
            o += k
            i += 2
        else:
            img[o] = pal[b - 1] if b - 1 < len(pal) else (0, 0, 0, 255)
            o += 1
            i += 1
    return img.reshape(H, W, 4)


def collect():
    """[(组, 名字, 图)]：hud、veh、ammo（2 倍）、ammoG（2 倍去色）、ammo1、ammo1G"""
    items = []
    for nm, t in sorted(hud_icons().items()):
        items.append(('hud', nm, dec_hud(t)))
    vsrc = open(os.path.join(RS, 'VehPics.lua'), encoding='utf-8').read()
    W = int(re.search(r'\n  w = (\d+), h = (\d+)', vsrc).group(1))
    H = int(re.search(r'\n  w = (\d+), h = (\d+)', vsrc).group(2))
    for nm, t in sorted(section(vsrc, 'pics', 2).items()):
        items.append(('veh', nm, dec_pal(t, W, H)))
    asrc = open(os.path.join(RS, 'AmmoPics.lua'), encoding='utf-8').read()
    for sec, grp in (('pics', 'ammo'), ('pics1', 'ammo1')):
        for nm, t in sorted(section(asrc, sec, 2).items()):
            items.append((grp, nm, dec_pal(t, t['w'], t['h'])))
            items.append((grp + 'G', nm, dec_pal(t, t['w'], t['h'], gray=True)))
    return items


def pack(items):
    """货架法排进 SHEET² 的图集（高的先排）；平铺用的单独一张。返回 sheets（RGBA 数组）、位置表 {组: {名字: [张, x, y, w, h]}}"""
    sheets, where = [], {}
    order = sorted([it for it in items if not (it[0] == 'hud' and it[1] in TILE)], key=lambda it: (-it[2].shape[0], -it[2].shape[1], it[0], it[1]))
    cur = None
    x = y = rowH = 0

    def new_sheet():
        sheets.append(np.zeros((SHEET, SHEET, 4), np.uint8))
        return len(sheets) - 1
    for grp, nm, img in order:
        h, w = img.shape[:2]
        bw, bh = w + PAD * 2, h + PAD * 2
        if cur is None:
            cur = new_sheet()
        if x + bw > SHEET:
            x, y, rowH = 0, y + rowH, 0
        if y + bh > SHEET:
            cur = new_sheet()
            x = y = rowH = 0
        padded = np.pad(img, ((PAD, PAD), (PAD, PAD), (0, 0)), mode='edge')
        padded[:PAD, :, 3] = 0   # 外扩的那圈：颜色照边缘、透明（不在图外多画一圈）
        padded[-PAD:, :, 3] = 0
        padded[:, :PAD, 3] = 0
        padded[:, -PAD:, 3] = 0
        sheets[cur][y:y + bh, x:x + bw] = padded
        where.setdefault(grp, {})[nm] = [cur, x + PAD, y + PAD, w, h]
        x += bw
        rowH = max(rowH, bh)
    for grp, nm, img in items:   # 平铺用的：单独一张，整张就是这幅图
        if grp == 'hud' and nm in TILE:
            sheets.append(img.copy())
            where.setdefault(grp, {})[nm] = [len(sheets) - 1, 0, 0, img.shape[1], img.shape[0], 1]
    return sheets, where


def layout_sig(sheets, where):
    """位置表的记号：几张图集、每幅图在哪（图的内容不算：只换了内容、位置没动的，旧图集照样能截）"""
    return hashlib.md5(json.dumps([len(sheets), where], sort_keys=True).encode()).hexdigest()[:8]


def write_glb(sheets, path, sig=None):
    G = dict(asset=dict(version='2.0', generator='tools/models/picatlas.py'), scene=0, scenes=[dict(nodes=[])], nodes=[], meshes=[], accessors=[], bufferViews=[],
             buffers=[], materials=[], textures=[], images=[], samplers=[dict(magFilter=9729, minFilter=9729, wrapS=33071, wrapT=33071)])
    blob = bytearray()

    def add_view(data, target=None):
        while len(blob) % 4:
            blob.append(0)
        o = len(blob)
        blob.extend(data)
        v = dict(buffer=0, byteOffset=o, byteLength=len(data))
        if target:
            v['target'] = target
        G['bufferViews'].append(v)
        return len(G['bufferViews']) - 1

    def add_acc(arr, typ, comp, target=None, minmax=False):
        a = np.ascontiguousarray(arr)
        d = dict(bufferView=add_view(a.tobytes(), target), componentType=comp, count=int(a.shape[0]), type=typ)
        if minmax:
            d['min'] = a.min(0).tolist()
            d['max'] = a.max(0).tolist()
        G['accessors'].append(d)
        return len(G['accessors']) - 1
    for k, sh in enumerate(sheets):
        key = 'uiatlas%d' % k
        b = io.BytesIO()
        Image.fromarray(sh, 'RGBA').save(b, 'PNG', optimize=True)
        G['images'].append(dict(bufferView=add_view(b.getvalue()), mimeType='image/png'))
        G['textures'].append(dict(source=len(G['images']) - 1, sampler=0))
        G['materials'].append(dict(name=key, alphaMode='BLEND', doubleSided=True,
                                   pbrMetallicRoughness=dict(baseColorTexture=dict(index=len(G['textures']) - 1), metallicFactor=0.0, roughnessFactor=1.0)))
        Sz = 10.0
        P = np.array([[-Sz, 0, -Sz], [Sz, 0, -Sz], [Sz, 0, Sz], [-Sz, 0, Sz]], np.float32)
        Nn = np.tile(np.array([0, 1, 0], np.float32), (4, 1))
        U = np.array([[0, 0], [1, 0], [1, 1], [0, 1]], np.float32)
        T = np.array([0, 2, 1, 0, 3, 2], np.uint32)
        prim = dict(attributes=dict(POSITION=add_acc(P, 'VEC3', 5126, 34962, True), NORMAL=add_acc(Nn, 'VEC3', 5126, 34962),
                                    TEXCOORD_0=add_acc(U, 'VEC2', 5126, 34962)), indices=add_acc(T, 'SCALAR', 5125, 34963), material=len(G['materials']) - 1)
        G['meshes'].append(dict(name='N_%s__Body' % key, primitives=[prim]))
        G['nodes'].append(dict(name='N_%s__Body' % key, mesh=len(G['meshes']) - 1, translation=[float(k * 25), 0.0, 0.0]))
        G['scenes'][0]['nodes'].append(len(G['nodes']) - 1)
    if sig:   # 记号那一小块（不贴图）：名字里带位置表的记号
        P = np.array([[-1, 0, -1], [1, 0, -1], [1, 0, 1], [-1, 0, 1]], np.float32)
        Nn = np.tile(np.array([0, 1, 0], np.float32), (4, 1))
        T = np.array([0, 2, 1, 0, 3, 2], np.uint32)
        prim = dict(attributes=dict(POSITION=add_acc(P, 'VEC3', 5126, 34962, True), NORMAL=add_acc(Nn, 'VEC3', 5126, 34962)), indices=add_acc(T, 'SCALAR', 5125, 34963))
        G['meshes'].append(dict(name='N_uiatlassig%s__Body' % sig, primitives=[prim]))
        G['nodes'].append(dict(name='N_uiatlassig%s__Body' % sig, mesh=len(G['meshes']) - 1, translation=[float(len(sheets) * 25), 0.0, 0.0]))
        G['scenes'][0]['nodes'].append(len(G['nodes']) - 1)
    while len(blob) % 4:
        blob.append(0)
    G['buffers'].append(dict(byteLength=len(blob)))
    js = json.dumps(G, separators=(',', ':')).encode()
    js += b' ' * ((4 - len(js) % 4) % 4)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb') as f:
        f.write(struct.pack('<4sII', b'glTF', 2, 12 + 8 + len(js) + 8 + len(blob)))
        f.write(struct.pack('<I4s', len(js), b'JSON'))
        f.write(js)
        f.write(struct.pack('<I4s', len(blob), b'BIN\x00'))
        f.write(bytes(blob))


def write_lua(sheets, where, path, sig=None):
    L = ['--!optimize 2',   # 大表：Luau 优化级别（原来每次生成完手加，12-16 收进生成器）
         '-- 自动生成（tools/models/picatlas.py），别手改：界面图的图集位置表（用户 11-30「进了游戏，那个科技树里面载具图片显示不出来」）——',
         '--   models/ui/picatlas.glb 的 N_uiatlas<张>__Body 各贴着一张图集（导入时上传成普通图片）；客户端 HudArt.lua 导入了就用',
         '--   ImageLabel.Image = 那张的贴图、ImageRectOffset = (x, y)、ImageRectSize = (w, h) 显示，不用 EditableImage',
         '--   组：hud（HudIcons）、veh（VehPics）、ammo / ammoG（AmmoPics 2 倍彩色 / 去色）、ammo1 / ammo1G（1 倍）；',
         '--   [名字] = { 张（从 0 数）, x, y, w, h [, 1 = 整张就是这幅图（平铺用）] }',
         'return {',
         '  n = %d,' % len(sheets)]
    if sig:
        L.append('  sig = "%s",   -- 位置表的记号：图集里有一块 N_uiatlassig<sig>__Body 才算导入的是这一版（HudArt.lua）' % sig)
    for grp in ('hud', 'veh', 'ammo', 'ammoG', 'ammo1', 'ammo1G'):
        tb = where.get(grp, {})
        L.append('  %s = {' % grp)
        for nm in sorted(tb):
            L.append('    %s = { %s },' % (nm, ', '.join(str(v) for v in tb[nm])))
        L.append('  },')
    L.append('}')
    open(path, 'w', encoding='utf-8').write('\n'.join(L) + '\n')


items = collect()
sheets, where = pack(items)
SIG = layout_sig(sheets, where)
write_glb(sheets, OUT_GLB, SIG)
write_lua(sheets, where, OUT_LUA, SIG)
print('%d 幅图 → %d 张图集；%s %.1f MB；%s' % (len(items), len(sheets), OUT_GLB, os.path.getsize(OUT_GLB) / 1e6, OUT_LUA))
print('  位置表的记号 %s（图集里的 N_uiatlassig%s__Body）' % (SIG, SIG))
for g in ('hud', 'veh', 'ammo', 'ammoG', 'ammo1', 'ammo1G'):
    print('  %s：%d 幅' % (g, len(where.get(g, {}))))
if PREV:
    os.makedirs(PREV, exist_ok=True)
    for k, sh in enumerate(sheets):
        bg = Image.new('RGBA', (sh.shape[1], sh.shape[0]), (40, 44, 48, 255))
        bg.alpha_composite(Image.fromarray(sh, 'RGBA'))
        bg.convert('RGB').save(os.path.join(PREV, 'atlas%d.png' % k))
    print('预览', PREV)
