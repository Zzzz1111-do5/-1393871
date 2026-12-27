# 挂载表的写实挂弹图打包（用户 12-01：「主页飞机挂载ui复刻这个 导弹也要用这个角度 实拍图」）：
#   tools/models/storepics_blender.py 渲的 <名字>.png（正面略偏、透明背景）
#   → 缩到 SIZE × SIZE（先预乘再缩：边上不起黑边）、裁成圆（界面上圆形的类别底色衬在后面，同战雷挂载窗口的圆形小图）
#   → 透明边外扩 BLEED 圈边缘色（解码时照写：缩小显示时边上不混黑）、每张自己的调色板（≤ COLORS 色，带透明度）、
#     透明像素连成串只记个数、同一色连着的记「再重复几个」（编码同 AmmoPics：0 + 个数 = 透明串，255 + 个数 = 上一个像素再重复几个）
#   → src/ReplicatedStorage/StorePics.lua（pics 图、w 武器型号 → 图（同一个外形的几种弹共用一张）、atlas 图集里的位置）
#   → models/ui/storepics.glb：一张图集（N_uistore0__Body，Studio「导入 3D」时贴图上传成普通图片，Imports.lua 收进 Imported.Scenery）——
#     上线的游戏里 EditableImage 要另开权限：导入了图集就用 ImageLabel 的 ImageRectOffset / ImageRectSize 截出来（HudArt.lua G.storePic）
#   python3 -I tools/models/storepics.py <渲染目录> [size=64] [colors=128] [bleed=2] [preview=<目录>]
import base64, io, json, os, re, struct, sys
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
SRC = sys.argv[1]
OPT = dict(a.split('=', 1) for a in sys.argv[2:] if '=' in a)
SIZE = int(OPT.get('size', 64))
COLORS = int(OPT.get('colors', 128))
BLEED = int(OPT.get('bleed', 2))
PREV = OPT.get('preview')
A_MIN = 6
PAD = 2
SHEET_W, SHEET_H = 1024, 512
# 同一个外形（正面看分不出来）的几种弹共用一张：AIM-9M = AIM-9L、AIM-7F / 阿斯派德 = AIM-7M、R-74M2 = R-73、R-27ER = R-27R、
#   9M114 = 9M120（同一种发射筒弹）、雷霆-2 = GBU-12（宝石路一类）、GBU-32 / 38 = GBU-31（联合直接攻击弹药，只差粗细）、FFAR 火箭巢 = 九头蛇（同一种 19 管巢）
#   12-19 GBU-10 / GBU-27（F-117A）= GBU-12：都是宝石路（小图上只差粗细；单独渲的话图集要整个重排、得重导 storepics.glb）
ALIAS = {'aim9m': 'aim9l', 'aim7f': 'aim7m', 'aspide': 'aim7m', 'r74': 'r73', 'r27er': 'r27r', 'shturm': 'ataka', 'lt2': 'gbu12',
         'gbu32': 'gbu31', 'gbu38': 'gbu31', 'ffar': 'hydra', 'hydra7': 'hydra', 'gbu10': 'gbu12', 'gbu27': 'gbu12'}


def w_keys():
    """AirDefs.W 里挂在飞机上的那几类（空空、空地、炸弹、火箭巢、副油箱）"""
    txt = open(os.path.join(ROOT, 'src', 'ReplicatedStorage', 'AirDefs.lua'), encoding='utf-8').read()
    i = txt.index('AirDefs.W = {')
    j = txt.index('\n}\n', i)
    return [k for k, kind in re.findall(r'\n  (\w+) = \{ kind = "(\w+)"', txt[i:j]) if kind in ('aam', 'agm', 'bomb', 'rkt', 'tank')]


def shrink(im, S):
    a = np.asarray(im.convert('RGBa').resize((S, S), Image.LANCZOS)).astype(np.float64)
    al = a[:, :, 3:4]
    rgb = np.where(al > 0, a[:, :, :3] * 255.0 / np.maximum(al, 1), 0)
    return np.dstack([rgb, al]).clip(0, 255)


def circle(arr):
    """裁成圆：半径 SIZE / 2 − 0.5，边上一个像素软过渡"""
    S = arr.shape[0]
    yy, xx = np.mgrid[0:S, 0:S]
    c = (S - 1) / 2.0
    d = np.sqrt((xx - c) ** 2 + (yy - c) ** 2)
    k = np.clip((S / 2.0 - 0.5) - d + 0.5, 0, 1)
    out = arr.copy()
    out[:, :, 3] = out[:, :, 3] * k
    return out


def bleed(arr, n):
    H, W = arr.shape[:2]
    have = arr[:, :, 3] >= A_MIN
    rgb = arr[:, :, :3].copy()
    grown = np.zeros((H, W), bool)
    for _ in range(n):
        acc = np.zeros((H, W, 3))
        cnt = np.zeros((H, W))
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            src = np.zeros((H, W), bool)
            col = np.zeros((H, W, 3))
            ys0, ys1 = max(0, dy), H + min(0, dy)
            xs0, xs1 = max(0, dx), W + min(0, dx)
            src[ys0 - dy:ys1 - dy, xs0 - dx:xs1 - dx] = have[ys0:ys1, xs0:xs1]
            col[ys0 - dy:ys1 - dy, xs0 - dx:xs1 - dx] = rgb[ys0:ys1, xs0:xs1]
            acc += col * src[:, :, None]
            cnt += src
        new = (~have) & (cnt > 0)
        rgb[new] = acc[new] / cnt[new][:, None]
        have = have | new
        grown |= new
    out = arr.copy()
    out[:, :, :3] = np.where(grown[:, :, None], rgb, arr[:, :, :3])
    return out, grown


def quant(px, colors, mode):
    n = len(px)
    if n == 0:
        return [], np.zeros(0, int)
    im = Image.fromarray(px.reshape(1, n, -1).astype('uint8'), mode)
    q = im.quantize(colors=max(1, min(colors, n)), method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE)
    idx = np.asarray(q).reshape(-1).astype(int)
    raw = q.getpalette(rawmode='RGBA' if mode == 'RGBA' else 'RGB')
    step = 4 if mode == 'RGBA' else 3
    used = int(idx.max()) + 1
    pal = [tuple(raw[i * step:i * step + step]) + (() if step == 4 else (0,)) for i in range(used)]
    return pal, idx


def encode(arr, colors):
    H, W = arr.shape[:2]
    vis = arr[:, :, 3] >= A_MIN
    arr, grown = bleed(arr, BLEED) if BLEED > 0 else (arr, np.zeros((H, W), bool))
    keep = vis | grown
    flat = arr.reshape(-1, 4).round().clip(0, 255)
    visf, grownf, keepf = vis.reshape(-1), grown.reshape(-1), keep.reshape(-1)
    nb = min(24, max(4, colors // 8)) if grownf.any() else 0
    pal_v, idx_v = quant(flat[visf], colors - nb, 'RGBA')
    pal_b, idx_b = quant(flat[grownf][:, :3], nb, 'RGB') if nb else ([], np.zeros(0, int))
    pal = [c for e in pal_v for c in e] + [c for e in pal_b for c in e]
    idx = np.zeros(W * H, int)
    idx[visf] = idx_v
    idx[grownf] = idx_b + len(pal_v)
    out = bytearray()
    i, N = 0, W * H
    while i < N:
        if not keepf[i]:
            j = i
            while j < N and not keepf[j] and j - i < 255:
                j += 1
            out.extend((0, j - i))
            i = j
            continue
        out.append(int(idx[i]) + 1)
        j = i + 1
        while j < N and keepf[j] and idx[j] == idx[i] and j - i - 1 < 255:
            j += 1
        if j - i - 1 >= 2:
            out.extend((255, j - i - 1))
            i = j
        else:
            i += 1
    # 解出来看一眼（同 HudArt.lua picPixels）：图集也拿解出来的这一份拼（和游戏里现解的一模一样）
    dec = np.zeros((W * H, 4), np.uint8)
    palA = np.array(pal, np.uint8).reshape(-1, 4)
    o, k = 0, 0
    while k < len(out):
        b = out[k]
        if b == 0:
            o += out[k + 1]
            k += 2
        elif b == 255:
            n = out[k + 1]
            dec[o:o + n] = dec[o - 1]
            o += n
            k += 2
        else:
            dec[o] = palA[b - 1]
            o += 1
            k += 1
    return base64.b64encode(bytes(pal)).decode(), base64.b64encode(bytes(out)).decode(), dec.reshape(H, W, 4)


def write_glb(sheet, path, key):
    G = dict(asset=dict(version='2.0', generator='tools/models/storepics.py'), scene=0, scenes=[dict(nodes=[])], nodes=[], meshes=[], accessors=[], bufferViews=[],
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
    b = io.BytesIO()
    Image.fromarray(sheet, 'RGBA').save(b, 'PNG', optimize=True)
    G['images'].append(dict(bufferView=add_view(b.getvalue()), mimeType='image/png'))
    G['textures'].append(dict(source=0, sampler=0))
    G['materials'].append(dict(name=key, alphaMode='BLEND', doubleSided=True,
                               pbrMetallicRoughness=dict(baseColorTexture=dict(index=0), metallicFactor=0.0, roughnessFactor=1.0)))
    Sz = 10.0
    P = np.array([[-Sz, 0, -Sz / 2], [Sz, 0, -Sz / 2], [Sz, 0, Sz / 2], [-Sz, 0, Sz / 2]], np.float32)
    Nn = np.tile(np.array([0, 1, 0], np.float32), (4, 1))
    U = np.array([[0, 0], [1, 0], [1, 1], [0, 1]], np.float32)
    T = np.array([0, 2, 1, 0, 3, 2], np.uint32)
    prim = dict(attributes=dict(POSITION=add_acc(P, 'VEC3', 5126, 34962, True), NORMAL=add_acc(Nn, 'VEC3', 5126, 34962),
                                TEXCOORD_0=add_acc(U, 'VEC2', 5126, 34962)), indices=add_acc(T, 'SCALAR', 5125, 34963), material=0)
    G['meshes'].append(dict(name='N_%s__Body' % key, primitives=[prim]))
    G['nodes'].append(dict(name='N_%s__Body' % key, mesh=0, translation=[0.0, 0.0, 0.0]))
    G['scenes'][0]['nodes'].append(0)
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


meta = json.load(open(os.path.join(SRC, 'meta.json'), encoding='utf-8'))
pics, decs = {}, {}
for name in sorted(meta):
    p = os.path.join(SRC, name + '.png')
    if not os.path.exists(p):
        continue
    arr = circle(shrink(Image.open(p).convert('RGBA'), SIZE))
    pal, d, dec = encode(arr, COLORS)
    pics[name] = (pal, d)
    decs[name] = dec
keys = w_keys()
wmap, miss = {}, []
for k in keys:
    nm = ALIAS.get(k, k)
    if nm in pics:
        wmap[k] = nm
    else:
        miss.append(k)
# 图集：一张 1024 × 512，一格 SIZE + 2 × PAD（四周外扩 PAD 像素边缘色、透明）
sheet = np.zeros((SHEET_H, SHEET_W, 4), np.uint8)
where = {}
x = y = 0
cell = SIZE + 2 * PAD
for name in sorted(decs):
    if x + cell > SHEET_W:
        x, y = 0, y + cell
    if y + cell > SHEET_H:
        raise SystemExit('图集放不下了：%d 张' % len(decs))
    padded = np.pad(decs[name], ((PAD, PAD), (PAD, PAD), (0, 0)), mode='edge')
    padded[:PAD, :, 3] = 0
    padded[-PAD:, :, 3] = 0
    padded[:, :PAD, 3] = 0
    padded[:, -PAD:, 3] = 0
    sheet[y:y + cell, x:x + cell] = padded
    where[name] = (x + PAD, y + PAD)
    x += cell
glb = os.path.join(ROOT, 'models', 'ui', 'storepics.glb')
write_glb(sheet, glb, 'uistore0')
L = ['-- 自动生成（tools/models/storepics.py），别手改：挂载表的写实挂弹图（用户 12-01「主页飞机挂载ui复刻这个 导弹也要用这个角度 实拍图」）——',
     '--   Blender 按真弹的尺寸建模渲的（tools/models/storepics_blender.py）：弹头迎着镜头、略偏一点（右 6°、上 5°），透视，每一枚塞满一个圆；',
     '--   %d × %d，裁成圆（界面上衬一块圆形的类别底色：对空灰绿、对地橙褐……，LoadoutWin.lua）；透明像素里外扩了 %d 圈边缘色（解码时照写）；' % (SIZE, SIZE, BLEED),
     '--   pics[图] = { f = "r", p = 调色板（base64，每色 RGBA 4 字节，第 i 色是索引 i）, d = 像素（base64：0 后面一个字节 = 连续几个透明像素；',
     '--     255 后面一个字节 = 上一个像素再重复几个；否则 = 调色板第几色）}；w：AirDefs.W 的型号 → 图（外形一样的几种共用一张）；',
     '--   atlas[图] = { x, y }：models/ui/storepics.glb 那张图集（N_uistore0__Body）里的左上角，宽高都是 size；',
     '--   重新生成：/usr/local/bin/blender -b --factory-startup -P tools/models/storepics_blender.py -- <目录>',
     '--            python3 -I tools/models/storepics.py <目录>',
     '--   客户端 HudArt.lua G.storePic / G.storePicOn：导入了图集就截图集，没导入现解成 EditableImage',
     'return {', '  size = %d,' % SIZE, '  sheet = "uistore0",', '  pics = {']
for name, (p, d) in pics.items():
    L.append('    %s = { f = "r", p = "%s", d = "%s" },' % (name, p, d))
L.append('  },')
L.append('  w = { ' + ', '.join('%s = "%s"' % kv for kv in sorted(wmap.items())) + ' },')
L.append('  atlas = { ' + ', '.join('%s = { %d, %d }' % (k, v[0], v[1]) for k, v in sorted(where.items())) + ' },')
L.append('}')
dst = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'StorePics.lua')
open(dst, 'w', encoding='utf-8').write('\n'.join(L) + '\n')
sz = sum(len(p) + len(d) for (p, d) in pics.values())
print('%d 张图、%d 个型号 → %s（%.1f KB，图 %.1f KB）；图集 %s（%.1f KB）' % (len(pics), len(wmap), dst, os.path.getsize(dst) / 1024, sz / 1024, glb,
                                                             os.path.getsize(glb) / 1024))
if miss:
    print('还没有图的型号：', ', '.join(miss))
if PREV:
    os.makedirs(PREV, exist_ok=True)
    bg = Image.new('RGBA', (SHEET_W, SHEET_H), (40, 44, 48, 255))
    bg.alpha_composite(Image.fromarray(sheet, 'RGBA'))
    bg.convert('RGB').save(os.path.join(PREV, 'storeatlas.png'))
    print('预览', os.path.join(PREV, 'storeatlas.png'))
