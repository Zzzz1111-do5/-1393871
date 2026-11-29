# 雪山白天的天空盒（远山）：tools/snow/skyfar.py 烘的六张图 → models/snow/skyfar.glb（每张图贴在一块薄片上：N_farft__Body …）
#   python3 -I tools/snow/skyfar_pack.py <skyfar.py 的输出目录> models/snow/skyfar.glb [预览图]
#   Roblox 的天空盒（Sky.SkyboxFt / Bk / Lf / Rt / Up / Dn）只认上传过的图片：Studio「导入 3D」导入这个文件时把六张图传上去，
#   开服收进 ReplicatedStorage.Imported.Scenery.far??；Client/SnowLook.lua 读出贴图编号，白天设到 Sky 上（同 tools/snow/sky.py 的星空）
import sys, os, io, json, struct
import numpy as np
from PIL import Image

SRC, OUT = sys.argv[1], sys.argv[2]
PREV = sys.argv[3] if len(sys.argv) > 3 else None
KEYS = ('ft', 'bk', 'lf', 'rt', 'up', 'dn')
faces = {k: Image.open(os.path.join(SRC, 'far_%s.png' % k)).convert('RGB') for k in KEYS}

G = dict(asset=dict(version='2.0', generator='tools/snow/skyfar_pack.py'), scene=0, scenes=[dict(nodes=[])], nodes=[], meshes=[], accessors=[],
         bufferViews=[], buffers=[], materials=[], textures=[], images=[], samplers=[dict(magFilter=9729, minFilter=9987, wrapS=33071, wrapT=33071)])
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


for i, k in enumerate(KEYS):
    key = 'far' + k
    b = io.BytesIO()
    faces[k].save(b, 'JPEG', quality=93)
    G['images'].append(dict(bufferView=add_view(b.getvalue()), mimeType='image/jpeg'))
    G['textures'].append(dict(source=len(G['images']) - 1, sampler=0))
    G['materials'].append(dict(name=key, pbrMetallicRoughness=dict(baseColorTexture=dict(index=len(G['textures']) - 1), metallicFactor=0.0, roughnessFactor=1.0),
                               emissiveTexture=dict(index=len(G['textures']) - 1), emissiveFactor=[1, 1, 1]))
    Sz = 20.0
    P = np.array([[-Sz, 0, -Sz], [Sz, 0, -Sz], [Sz, 0, Sz], [-Sz, 0, Sz]], np.float32)
    N = np.tile(np.array([0, 1, 0], np.float32), (4, 1))
    U = np.array([[0, 0], [1, 0], [1, 1], [0, 1]], np.float32)
    T = np.array([0, 2, 1, 0, 3, 2], np.uint32)
    a_p = add_acc(P, 'VEC3', 5126, 34962, minmax=True)
    a_n = add_acc(N, 'VEC3', 5126, 34962)
    a_u = add_acc(U, 'VEC2', 5126, 34962)
    a_i = add_acc(T, 'SCALAR', 5125, 34963)
    G['meshes'].append(dict(name=f'N_{key}__Body', primitives=[dict(attributes=dict(POSITION=a_p, NORMAL=a_n, TEXCOORD_0=a_u), indices=a_i, material=len(G['materials']) - 1)]))
    G['nodes'].append(dict(name=f'N_{key}__Body', mesh=len(G['meshes']) - 1, translation=[float((i % 3) * 50), 0.0, float((i // 3) * 50)]))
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
if PREV:   # 预览：立方体展开（十字）
    W = 256
    sheet = Image.new('RGB', (W * 4, W * 3), (40, 0, 40))
    pos = {'up': (1, 0), 'lf': (0, 1), 'ft': (1, 1), 'rt': (2, 1), 'bk': (3, 1), 'dn': (1, 2)}
    for k, (cx, cy) in pos.items():
        sheet.paste(faces[k].resize((W, W)), (cx * W, cy * W))
    sheet.save(PREV)
