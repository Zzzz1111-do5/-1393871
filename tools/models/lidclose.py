# 把原模型里做成开着的舱盖转回关着（用户 11-29「坦克的盖子不要打开」）：GLB 里点名的那一块网格，盒子里「立起来的」连通块
#   （包围盒中心在盒子里、最高点高过 stand）绕铰链（平行 X 轴，过 (y, z)）转 deg 度，位置、法线一起转；别的块、材质、贴图、UV 一律不动
#   python3 -I tools/models/lidclose.py <进.glb> <出.glb> <规则.json 里的键>
#   规则在 tools/models/lidclose.json：{ "<键>": { "part": "V_m1a1i__Turret_2", "rename": "V_m1a1i__TurretL_2",
#     "box": [x0, x1, y0, y1, z0, z1], "stand": 7.85, "hinge": [y, z], "deg": -90, "shift": [dx, dy, dz] } }
#   坐标是 glb 里的世界坐标（格，原点车底中心，X 右、Y 上、−Z 朝前，同 ImportedMeta）；deg 负的是往前（−Z）合上
#   shift：转完再整体挪多少（原模型开着的舱盖架在支臂上、不贴着舱圈，光转合不严）
#   rename：改了的块换个新名字——ImportedMeta 里新块记 rep = { 旧块 }（VehModels：导入了新块就不用旧块，没重新导入的照旧用旧块）
#   最后打印新块的包围盒（ImportedMeta 那一行的 c、s）
import json, os, struct, sys
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import glbio

src, dst, key = sys.argv[1], sys.argv[2], sys.argv[3]
R = json.load(open(os.path.join(HERE, "lidclose.json"), encoding="utf-8"))[key]
J, BIN = glbio.read_glb(src)
BIN = bytearray(BIN)
names = [n.get("name") for n in J["nodes"]]
ni = names.index(R["part"])
parent = {}
for i, n in enumerate(J["nodes"]):
    for c in n.get("children", []):
        parent[c] = i
M = np.eye(4)
i = ni
while i is not None:
    M = glbio.node_local(J["nodes"][i]) @ M
    i = parent.get(i)
Minv = np.linalg.inv(M)
x0, x1, y0, y1, z0, z1 = R["box"]
hy, hz = R["hinge"]
th = np.radians(R["deg"])
ct, sn = np.cos(th), np.sin(th)
Rot = np.array([[1, 0, 0], [0, ct, -sn], [0, sn, ct]])   # 绕 X 轴：y' = y cos − z sin，z' = y sin + z cos
mesh = J["meshes"][J["nodes"][ni]["mesh"]]


def write_acc(ai, arr):
    a = J["accessors"][ai]
    bv = J["bufferViews"][a["bufferView"]]
    assert a["componentType"] == 5126, "只改 float 的顶点数据"
    start = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    stride = bv.get("byteStride", 0) or 12
    for k in range(a["count"]):
        struct.pack_into("<3f", BIN, start + k * stride, *[float(v) for v in arr[k]])
    if "min" in a:
        a["min"] = [float(v) for v in arr.min(0)]
        a["max"] = [float(v) for v in arr.max(0)]


lo_all, hi_all, nmoved = None, None, 0
for pr in mesh["primitives"]:
    ai = pr["attributes"]["POSITION"]
    P = glbio.accessor(J, BIN, ai).astype(np.float64)
    W = (M[:3, :3] @ P.T).T + M[:3, 3]
    idx = glbio.accessor(J, BIN, pr["indices"]).reshape(-1).astype(np.int64)
    par = np.arange(len(P))

    def find(a):
        r = a
        while par[r] != r:
            r = par[r]
        while par[a] != r:
            par[a], a = r, par[a]
        return r
    for a, b, c in idx.reshape(-1, 3):
        ra, rb, rc = find(a), find(b), find(c)
        par[rb] = ra
        par[find(rc)] = ra
    roots = np.array([find(v) for v in range(len(P))])
    move = np.zeros(len(P), bool)
    for r in np.unique(roots):
        vs = np.where(roots == r)[0]
        w = W[vs]
        c = (w.min(0) + w.max(0)) / 2
        if x0 < c[0] < x1 and y0 < c[1] < y1 and z0 < c[2] < z1 and w[:, 1].max() > R["stand"]:
            move[vs] = True
    nmoved += int(move.sum())
    piv = np.array([0.0, hy, hz])
    W2 = W.copy()
    W2[move] = (Rot @ (W[move] - piv).T).T + piv
    W2[move] += np.array(R.get("shift", [0, 0, 0]), dtype=np.float64)   # 原模型的舱盖架在支臂上、离舱圈有一截：转完再挪到舱圈上
    P2 = (Minv[:3, :3] @ W2.T).T + Minv[:3, 3]
    write_acc(ai, P2)
    if "NORMAL" in pr["attributes"]:
        ni_ = pr["attributes"]["NORMAL"]
        N = glbio.accessor(J, BIN, ni_).astype(np.float64)
        Nw = (M[:3, :3] @ N.T).T
        Nw[move] = (Rot @ Nw[move].T).T
        N2 = (Minv[:3, :3] @ Nw.T).T
        N2 /= np.maximum(np.linalg.norm(N2, axis=1, keepdims=True), 1e-9)
        write_acc(ni_, N2)
    lo, hi = W2.min(0), W2.max(0)
    lo_all = lo if lo_all is None else np.minimum(lo_all, lo)
    hi_all = hi if hi_all is None else np.maximum(hi_all, hi)

if R.get("rename"):
    J["nodes"][ni]["name"] = R["rename"]
    mesh["name"] = R["rename"]
js = json.dumps(J, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
js += b" " * ((4 - len(js) % 4) % 4)
binb = bytes(BIN) + b"\0" * ((4 - len(BIN) % 4) % 4)
out = b"glTF" + struct.pack("<II", 2, 12 + 8 + len(js) + 8 + len(binb))
out += struct.pack("<I4s", len(js), b"JSON") + js + struct.pack("<I4s", len(binb), b"BIN\x00") + binb
open(dst, "wb").write(out)
c, s = (lo_all + hi_all) / 2, hi_all - lo_all
print("转了 %d 个顶点；%s 新包围盒 c = { %.3f, %.3f, %.3f }, s = { %.3f, %.3f, %.3f }" % (nmoved, R.get("rename") or R["part"], *c, *s))
