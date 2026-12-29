"""实物扫描的七种大石头（models/rocks/rocks.glb，署名见 models/rocks/credits.txt）→ ReplicatedStorage/RockArt.lua：不用导入，客户端 RockBake.lua 现场拼、服务器拿中档当碰撞体"""
import sys, os, numpy as np, trimesh
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import meshcodec as mc, imgcodec as ic
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); s = trimesh.load(ROOT+"/models/rocks/rocks.glb", process=False); items, tot = {}, 0
for n, g in s.geometry.items():
    b = mc.enc(g.vertices, g.faces, g.vertex_normals, g.visual.uv); V, F, N, T = mc.dec(b); tot += len(ic.pack(b)); k = n[4:].replace("__", "_"); items[k] = b
    a = np.sort(np.round(np.asarray(g.vertices)[g.faces].mean(1), 2).view([("", float)]*3).ravel()); c = np.sort(np.round(V[F].mean(1), 2).view([("", float)]*3).ravel()); print(k, len(V), len(F), "压后", len(ic.pack(b))//1024, "KB", "包围盒差", float(np.abs(V.min(0)-g.vertices.min(0)).max().round(4)), "法线差", float(np.degrees(np.arccos(np.clip((N*mc.unocta(mc.octa(N))).sum(1), -1, 1))).max().round(2)))
ic.lua(ROOT+"/src/ReplicatedStorage/RockArt.lua", "-- 实物扫描的七种大石头，每种三档（H 近、M 中、L 远）：tools/models/rockart.py 生成，别手改；格式见 MeshCodec.lua。署名见 models/rocks/credits.txt（CC BY 4.0）", items); print("一共", tot//1024, "KB")
