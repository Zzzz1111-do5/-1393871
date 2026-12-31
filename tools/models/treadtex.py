# 履带印的贴图（12-12 用户「履带印子太假」）：一节履带板压出来的横纹、中间导向齿那道窄缝、两边被挤起来的沙棱、软边，
#   画成一张带透明度的图（宽 = 履带宽，长 = 一段印子 SEG = 2.4 格 ≈ 0.86 米，五节板），沿长度方向首尾相接（一段接一段铺不露缝）；
#   写进 models/ui/tread.glb：一块薄片 N_tread__Body（上下两面都贴图：Roblox 导入时不管翻没翻，从上面都看得见），
#   宽 1 × 长 3（不是正方形：客户端看导入后的 Size 哪边长，就知道导入器有没有把它转了 90°）。
#   Studio「导入 3D」时贴图上传成普通图片，Imports.lua 收进 Imported.Scenery.tread；客户端 View.lua 克隆它铺履带印（没导入就用纯色薄片）
#   python3 -I tools/models/treadtex.py [预览图.png]
import io, json, os, struct, sys
import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "models", "ui", "tread.glb")

W, H = 128, 512          # u 横过履带（宽）、v 顺着履带（长）
PADS = 5                 # 一段五节板（节距 ≈ 17 厘米）


def tex():
    u = (np.arange(W) + 0.5) / W
    v = (np.arange(H) + 0.5) / H
    U, V = np.meshgrid(u, v)
    # 顺着长度方向周期的噪声（整数频率：首尾接得上）
    rng = np.random.default_rng(12)

    def pnoise(nu, nv, amp):
        out = np.zeros_like(U)
        for _ in range(nu):
            fu = rng.uniform(0.3, 2.2)   # 横过履带最多两个来回：大块深浅（原来到 9 个来回，近看板印里一团团的像乱写的字）
            fv = rng.integers(1, nv + 1)
            pu, pv = rng.uniform(0, 2 * np.pi, 2)
            out += np.sin(2 * np.pi * fu * U + pu) * np.sin(2 * np.pi * fv * V + pv)
        out /= max(1, nu) ** 0.5
        return out * amp

    lowN = pnoise(8, 3, 0.3)         # 大块深浅（土压得不均匀，只改透明度）

    def smooth(e0, e1, x):
        t = np.clip((x - e0) / (e1 - e0), 0, 1)
        return t * t * (3 - 2 * t)

    # 软边：两边各 8% 渐隐，边沿稍微不齐
    wob = 0.012 * np.sin(2 * np.pi * 3 * V + 1.3) + 0.007 * np.sin(2 * np.pi * 7 * V)
    side = np.minimum(U, 1 - U) + wob
    edge = smooth(0.01, 0.09, side)
    # 每节履带板：导向齿两边各一块平底的长方形印（板与板之间、中间导向齿那道缝压得浅）
    ph = (V * PADS) % 1.0
    along = smooth(0.08, 0.14, ph) * (1 - smooth(0.58, 0.66, ph))
    across = smooth(0.06, 0.12, side) * (1 - np.exp(-((U - 0.5) / 0.035) ** 2) * 0.85)
    pad = along * across
    lip = np.exp(-((ph - 0.11) / 0.028) ** 2) * across        # 印的前沿：一道影子（深）
    hi = np.exp(-((ph - 0.67) / 0.03) ** 2) * across          # 印的后沿：被挤起来的一道（亮）
    ridge = np.exp(-((ph - 0.83) / 0.06) ** 2) * across       # 节与节之间鼓起来的土（亮）
    berm = np.exp(-((np.minimum(U, 1 - U) - 0.05) / 0.03) ** 2)   # 两边被挤出来的沙棱（亮）
    # 暗层：整条压实稍暗 + 板印 + 前沿影子；亮层：后沿、节间、两边沙棱
    ad = (0.12 * edge + 0.24 * pad + 0.16 * lip) * (1 + lowN)
    al = (0.16 * hi + 0.10 * ridge + 0.24 * berm) * (1 + 0.6 * lowN)
    al *= smooth(0.0, 0.05, np.minimum(U, 1 - U))
    ad = np.clip(ad, 0, 0.62)
    al = np.clip(al, 0, 0.42)
    dark = np.array([58, 46, 33], np.float64)
    light = np.array([204, 182, 140], np.float64)
    A = al + ad * (1 - al)
    col = (light[None, None, :] * al[..., None] + dark[None, None, :] * (ad * (1 - al))[..., None]) / np.maximum(A, 1e-4)[..., None]
    img = np.dstack([np.clip(col, 0, 255), np.clip(A * 255, 0, 255)]).astype(np.uint8)
    return img


def write_glb(img, path):
    G = dict(asset=dict(version="2.0", generator="tools/models/treadtex.py"), scene=0, scenes=[dict(nodes=[0])], nodes=[], meshes=[], accessors=[],
             bufferViews=[], buffers=[], materials=[], textures=[], images=[], samplers=[dict(magFilter=9729, minFilter=9987, wrapS=33071, wrapT=10497)])
    blob = bytearray()

    def add_view(data, target=None):
        while len(blob) % 4:
            blob.append(0)
        o = len(blob)
        blob.extend(data)
        v = dict(buffer=0, byteOffset=o, byteLength=len(data))
        if target:
            v["target"] = target
        G["bufferViews"].append(v)
        return len(G["bufferViews"]) - 1

    def add_acc(arr, typ, comp, target=None, minmax=False):
        a = np.ascontiguousarray(arr)
        d = dict(bufferView=add_view(a.tobytes(), target), componentType=comp, count=int(a.shape[0]), type=typ)
        if minmax:
            d["min"] = a.min(0).tolist()
            d["max"] = a.max(0).tolist()
        G["accessors"].append(d)
        return len(G["accessors"]) - 1

    b = io.BytesIO()
    Image.fromarray(img, "RGBA").save(b, "PNG", optimize=True)
    G["images"].append(dict(bufferView=add_view(b.getvalue()), mimeType="image/png"))
    G["textures"].append(dict(source=0, sampler=0))
    G["materials"].append(dict(name="tread", alphaMode="BLEND", doubleSided=True,
                               pbrMetallicRoughness=dict(baseColorTexture=dict(index=0), metallicFactor=0.0, roughnessFactor=1.0)))
    # 宽 1（x）× 长 3（z）、厚 0.01：上面一片朝上、下面一片朝下，两片都贴同一张图
    hx, hz, hy = 0.5, 1.5, 0.005
    P, N, UV, T = [], [], [], []
    for sgn in (1, -1):
        base = len(P)
        y = hy * sgn
        for (x, z) in ((-hx, -hz), (hx, -hz), (hx, hz), (-hx, hz)):
            P.append([x, y, z])
            N.append([0, sgn, 0])
            UV.append([(x + hx) / (2 * hx), (z + hz) / (2 * hz)])
        if sgn > 0:
            T += [base, base + 2, base + 1, base, base + 3, base + 2]
        else:
            T += [base, base + 1, base + 2, base, base + 2, base + 3]
    P = np.array(P, np.float32)
    N = np.array(N, np.float32)
    UV = np.array(UV, np.float32)
    T = np.array(T, np.uint32)
    prim = dict(attributes=dict(POSITION=add_acc(P, "VEC3", 5126, 34962, True), NORMAL=add_acc(N, "VEC3", 5126, 34962),
                                TEXCOORD_0=add_acc(UV, "VEC2", 5126, 34962)), indices=add_acc(T, "SCALAR", 5125, 34963), material=0)
    G["meshes"].append(dict(name="N_tread__Body", primitives=[prim]))
    G["nodes"].append(dict(name="N_tread__Body", mesh=0))
    while len(blob) % 4:
        blob.append(0)
    G["buffers"].append(dict(byteLength=len(blob)))
    js = json.dumps(G, separators=(",", ":")).encode()
    js += b" " * ((4 - len(js) % 4) % 4)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, 12 + 8 + len(js) + 8 + len(blob)))
        f.write(struct.pack("<I4s", len(js), b"JSON"))
        f.write(js)
        f.write(struct.pack("<I4s", len(blob), b"BIN\x00"))
        f.write(bytes(blob))


if __name__ == "__main__":
    im = tex()
    write_glb(im, OUT)
    print("wrote", OUT, os.path.getsize(OUT))
    if len(sys.argv) > 1:
        # 预览：铺在沙色地上、连着四段、两条履带
        sand = np.zeros((H * 2, 640, 3), np.float64)
        sand[:] = [196, 170, 128]
        rng = np.random.default_rng(3)
        sand *= (1 + rng.normal(0, 0.03, sand.shape[:2]))[..., None]
        strip = np.vstack([im, im]).astype(np.float64)
        for x0 in (140, 372):
            a = strip[..., 3:4] / 255
            sand[:, x0:x0 + W] = sand[:, x0:x0 + W] * (1 - a) + strip[..., :3] * a
        Image.fromarray(np.clip(sand, 0, 255).astype(np.uint8)).save(sys.argv[1])
        print("preview", sys.argv[1])
