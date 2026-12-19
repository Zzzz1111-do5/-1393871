# 界面图集 GLB：一张贴图 + 一块方片（N_<key>__Body）——Studio「导入 3D」时贴图上传成普通图片，Imports.lua 收进 Imported.Scenery，
#   HudArt.lua 的 atlasTex(key) 读出图片地址（同 storepics.py 里那份，12-03 抽出来给 actionicons_pack.py 用）
import io, json, os, struct

import numpy as np
from PIL import Image


def write_glb(sheet, path, key, gen='tools/models/uiatlas_glb.py'):
    G = dict(asset=dict(version='2.0', generator=gen), scene=0, scenes=[dict(nodes=[])], nodes=[], meshes=[], accessors=[], bufferViews=[],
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
