# 雪山小地图的卫星图 → models/snow/minimap.glb（用户 11-29「Studio 可以运行小地图，但是进游戏小地图就会变成紫色黑色的色块」）
#   上线的游戏里 EditableImage 要实名 + 游戏设置里开「允许网格 / 图像 API」，客户端还有内存上限（Studio 都没有），画不出来就是紫黑的错误贴图：
#   改成提前烘好（tools/snow/minimap_bake.lua，模拟器里跑 MapPaint，跟游戏里现画的同一套算法），「导入 3D」时贴图上传成普通图片，
#   客户端 MapUI.lua 读出贴图编号直接用 ImageLabel 显示——不再用 EditableImage
#   16 张图各贴在一块薄片上：N_msat<行><列>__Body（行从北往南、列从西往东，跟小地图那张正方形一样切 4 × 4）
#   python3 -I tools/snow/minimap.py <烘焙目录（sat_<行><列>.rgb）> <输出 glb> [预览图] [n=4] [px=1024]
import sys, os, json, struct, io
import numpy as np
from PIL import Image

SRC, OUT = sys.argv[1], sys.argv[2]
PREV = sys.argv[3] if len(sys.argv) > 3 and not sys.argv[3].startswith('n=') else None
N, PX = 4, 1024
for a in sys.argv[3:]:
    if a.startswith('n='):
        N = int(a[2:])
    if a.startswith('px='):
        PX = int(a[3:])

tiles = {}
for r in range(N):
    for c in range(N):
        raw = open(os.path.join(SRC, 'sat_%d%d.rgb' % (r, c)), 'rb').read()
        assert len(raw) == PX * PX * 3, ('大小不对', r, c, len(raw))
        tiles[(r, c)] = Image.fromarray(np.frombuffer(raw, np.uint8).reshape(PX, PX, 3), 'RGB')

G = dict(asset=dict(version='2.0', generator='tools/snow/minimap.py'), scene=0, scenes=[dict(nodes=[])], nodes=[], meshes=[], accessors=[], bufferViews=[],
         buffers=[], materials=[], textures=[], images=[], samplers=[dict(magFilter=9729, minFilter=9987, wrapS=33071, wrapT=33071)])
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
    v = add_view(a.tobytes(), target)
    d = dict(bufferView=v, componentType=comp, count=int(a.shape[0]), type=typ)
    if minmax:
        d['min'] = a.min(0).tolist()
        d['max'] = a.max(0).tolist()
    G['accessors'].append(d)
    return len(G['accessors']) - 1


for (r, c), img in sorted(tiles.items()):
    key = 'msat%d%d' % (r, c)
    b = io.BytesIO()
    img.save(b, 'JPEG', quality=90, subsampling=0)
    G['images'].append(dict(bufferView=add_view(b.getvalue()), mimeType='image/jpeg'))
    G['textures'].append(dict(source=len(G['images']) - 1, sampler=0))
    G['materials'].append(dict(name=key, pbrMetallicRoughness=dict(baseColorTexture=dict(index=len(G['textures']) - 1), metallicFactor=0.0, roughnessFactor=1.0)))
    Sz = 20.0
    P = np.array([[-Sz, 0, -Sz], [Sz, 0, -Sz], [Sz, 0, Sz], [-Sz, 0, Sz]], np.float32)
    Nn = np.tile(np.array([0, 1, 0], np.float32), (4, 1))
    U = np.array([[0, 0], [1, 0], [1, 1], [0, 1]], np.float32)
    T = np.array([0, 2, 1, 0, 3, 2], np.uint32)
    a_p = add_acc(P, 'VEC3', 5126, 34962, minmax=True)
    a_n = add_acc(Nn, 'VEC3', 5126, 34962)
    a_u = add_acc(U, 'VEC2', 5126, 34962)
    a_i = add_acc(T, 'SCALAR', 5125, 34963)
    G['meshes'].append(dict(name=f'N_{key}__Body', primitives=[dict(attributes=dict(POSITION=a_p, NORMAL=a_n, TEXCOORD_0=a_u), indices=a_i, material=len(G['materials']) - 1)]))
    G['nodes'].append(dict(name=f'N_{key}__Body', mesh=len(G['meshes']) - 1, translation=[float(c * 50), 0.0, float(r * 50)]))
    G['scenes'][0]['nodes'].append(len(G['nodes']) - 1)
while len(blob) % 4:
    blob.append(0)
G['buffers'].append(dict(byteLength=len(blob)))
js = json.dumps(G, separators=(',', ':')).encode()
js += b' ' * ((4 - len(js) % 4) % 4)
with open(OUT, 'wb') as f:
    f.write(struct.pack('<4sII', b'glTF', 2, 12 + 8 + len(js) + 8 + len(blob)))
    f.write(struct.pack('<I4s', len(js), b'JSON'))
    f.write(js)
    f.write(struct.pack('<I4s', len(blob), b'BIN\x00'))
    f.write(bytes(blob))
print('写好', OUT, '%.1f MB' % (os.path.getsize(OUT) / 1e6))
if PREV:
    W = 256
    sheet = Image.new('RGB', (W * N, W * N))
    for (r, c), img in tiles.items():
        sheet.paste(img.resize((W, W), Image.LANCZOS), (c * W, r * W))
    sheet.save(PREV)
    print('预览', PREV)
