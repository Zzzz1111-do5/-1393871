"""把 11-18「美军统一沙色」（livery.py）压成一个颜色的贴图换回原模型自己的（用户 12-29「有的甚至没有贴图，比如美国的 m2a3」）。
原贴图从 git 历史里取（7af8ae9a，换色之前最后一版），按材质名对上，图原样放回现在的 GLB；网格、块名、贴图坐标一个不动（先核对过贴图坐标没变）。
  python tools/models/unlivery.py [m2a3 stryker …]        不给就是全部"""
import json, os, struct, subprocess, sys, numpy as np
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."); OLD = "7af8ae9a"
KEYS = "m2a3 stryker hmmwv jltv m109 m163 patriot cram t625 pzh2000 ztz96".split()
def rd(b): n = struct.unpack("<I", b[12:16])[0]; return json.loads(b[20:20+n]), b[28+n:]
def acc(J, B, i): a = J["accessors"][i]; v = J["bufferViews"][a["bufferView"]]; t = {5126: np.float32, 5125: np.uint32, 5123: np.uint16}[a["componentType"]]; w = dict(SCALAR=1, VEC2=2, VEC3=3)[a["type"]]; return np.frombuffer(B, t, a["count"]*w, v.get("byteOffset", 0)+a.get("byteOffset", 0)).reshape(-1, w)
def faces(J, B):
    """面中心（四舍五入到 2 毫米）→ (材质名, 三个角的贴图坐标的平均)"""
    C, U, M = [], [], []
    for nd in J["nodes"]:
        if "mesh" not in nd: continue
        for q in J["meshes"][nd["mesh"]]["primitives"]:
            if "TEXCOORD_0" not in q["attributes"]: continue
            F = acc(J, B, q["indices"]).reshape(-1, 3).astype(int); P = acc(J, B, q["attributes"]["POSITION"])[F]+np.array(nd.get("translation", [0, 0, 0])); C.append(P.mean(1)); U.append(acc(J, B, q["attributes"]["TEXCOORD_0"])[F].mean(1)); M += [J["materials"][q["material"]]["name"]]*len(F)
    return np.concatenate(C), np.concatenate(U), np.array(M)
def run(k):
    from scipy.spatial import cKDTree
    p = f"{ROOT}/models/veh/{k}.glb"; nb = open(p, "rb").read(); ob = subprocess.run(["git", "-C", ROOT, "show", f"{OLD}:models/veh/{k}.glb"], capture_output=True, check=True).stdout; J, B = rd(nb); Jo, Bo = rd(ob); C, U, M = faces(J, B); Co, Uo, Mo = faces(Jo, Bo); lo, hi = C.min(0), C.max(0); lo2, hi2 = Co.min(0), Co.max(0)
    d, i = cKDTree(Co).query(C, distance_upper_bound=.01); ok = np.isfinite(d); same = ok.copy(); same[ok] = np.abs(U[ok]-Uo[i[ok]]).max(1) < 2e-3; mm = {}
    for a, b in zip(M[ok], Mo[i[ok]]): mm.setdefault(a, {}); mm[a][b] = mm[a].get(b, 0)+1
    mp = {a: max(b, key=b.get) for a, b in mm.items()}; by = {m["name"]: m for m in Jo["materials"]}; img = lambda J, m: (lambda t: J["textures"][t["index"]]["source"] if t is not None else None)(m.get("pbrMetallicRoughness", {}).get("baseColorTexture"))
    new = {}; fac = []
    for m in J["materials"]:
        o = by.get(mp.get(m["name"], m["name"]))
        if o is None: continue
        a, b = img(J, m), img(Jo, o)
        if a is not None and b is not None: new[a] = Jo["images"][b]
        elif a is not None or b is not None: fac.append(m["name"])
        if "baseColorFactor" in o.get("pbrMetallicRoughness", {}) and a is not None and b is not None: m.setdefault("pbrMetallicRoughness", {})["baseColorFactor"] = o["pbrMetallicRoughness"]["baseColorFactor"]
    # 重写二进制块：换掉的图接在后面，旧的那段不要
    views = J["bufferViews"]; out = bytearray(); dat = {}
    for a, im in new.items(): v = Jo["bufferViews"][im["bufferView"]]; dat[J["images"][a]["bufferView"]] = Bo[v.get("byteOffset", 0):v.get("byteOffset", 0)+v["byteLength"]]; J["images"][a]["mimeType"] = im.get("mimeType", "image/png")
    for i_, v in enumerate(views):
        b = dat.get(i_) or B[v.get("byteOffset", 0):v.get("byteOffset", 0)+v["byteLength"]]
        while len(out) % 4: out.append(0)
        v["byteOffset"] = len(out); v["byteLength"] = len(b); out += b
    while len(out) % 4: out.append(0)
    J["buffers"][0]["byteLength"] = len(out); j = json.dumps(J, separators=(",", ":"), ensure_ascii=False).encode(); j += b" "*(-len(j) % 4); open(p, "wb").write(struct.pack("<III", 0x46546C67, 2, 28+len(j)+len(out))+struct.pack("<II", len(j), 0x4E4F534A)+j+struct.pack("<II", len(out), 0x004E4942)+bytes(out))
    print(f"{k:9} 位置对上 {ok.mean()*100:5.1f}%  其中贴图坐标没变 {same[ok].mean()*100 if ok.any() else 0:5.1f}%  换回 {len(new)}/{len(J.get('images', []))} 张  {len(nb)//1024}K → {os.path.getsize(p)//1024}K", "对不上贴图的材质:" if fac else "", fac[:4], "尺寸", (hi-lo).round(1), (hi2-lo2).round(1))
if __name__ == "__main__":
    for k in sys.argv[1:] or KEYS: run(k)
