"""飞机发动机尾段（aft.glb）、推力矢量喷口（tvc.glb）：本来就是烘好的，不重做，只把里面的贴图拆成上传要的样子（c / n / r / m.jpg、parts.json），网格原样用。
  FILMTEX=输出目录 python tools/models/film_aft.py"""
import os, sys, json, struct, shutil, io, time, numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from embed import load_glb, lin2srgb
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); OUT = os.environ["FILMTEX"]
for key in ("aft", "tvc"):
    f = f"{ROOT}/models/air/{key}.glb"; d = f"{OUT}/air_{key}"; os.makedirs(d, exist_ok=True); shutil.copy(f, d + "/model.glb"); b = open(f, "rb").read(); n = struct.unpack("<I", b[12:16])[0]; g = json.loads(b[20:20 + n]); bn = b[28 + n:]
    img = {}
    for im in g.get("images", []): v = g["bufferViews"][im["bufferView"]]; img[im["name"]] = Image.open(io.BytesIO(bn[v.get("byteOffset", 0):v.get("byteOffset", 0) + v["byteLength"]])).convert("RGB")
    if key == "aft":
        o = img["aft_orm"].split(); q = dict(quality=95, subsampling=0); img["aft_base"].save(d + "/c.jpg", **q); img["aft_normal"].save(d + "/n.jpg", **q); o[1].save(d + "/r.jpg", quality=95); o[2].save(d + "/m.jpg", quality=95)
    blk, mats = load_glb(f); P = {}
    for name, prims in blk.items():
        c = np.zeros(3); w = 0; tex = False
        for r in prims:
            m = mats[r["mat"]]; T = r["P"][r["F"]]; a = np.linalg.norm(np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]), axis=1); big = m["tex"] is not None and min(m["tex"].m[0].shape[:2]) > 16; tex |= big
            x = m["tex"].get(r["UV"][r["F"]].mean(1), np.zeros(len(a)))[:, :3] * m["rgb"] if m["tex"] is not None else np.tile(m["rgb"], (len(a), 1)); c += (x * a[:, None]).sum(0); w += a.sum()
        P[name] = dict(c=[int(round(v * 255)) for v in lin2srgb(c / max(w, 1e-9))], t=int(tex), k=0, **({} if tex else dict(mat=1088 if key == "tvc" else 288)))      # 没贴图的：喷口是金属，烧红的那几块是发光材质
    json.dump(P, open(d + "/parts.json", "w")); open(d + "/DONE", "w").write(time.strftime("%H:%M:%S")); print(key, len(P), "块", "有贴图", sum(x["t"] for x in P.values()), {k: v for k, v in list(P.items())[:2] + list(P.items())[-1:]})
