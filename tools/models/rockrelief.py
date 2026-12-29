"""把 models/rocks/rocks.glb（实物扫描的七种石头）压成一张张高度图，写进 src/ReplicatedStorage/RockRelief.lua：
没导入石头模型的地点，World.lua 照它把石头直接写进体素地形（外形是真石头的，表面是 Roblox 官方的岩石材质）。
  python tools/models/rockrelief.py"""
import base64, os, re, numpy as np, trimesh
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); N = 40
meta = open(ROOT + "/src/ReplicatedStorage/RockMeta.lua", encoding="utf-8").read()
K = {m[0]: (m[1], float(m[2]), float(m[3]), [float(x) for x in m[4].split(",")], [float(x) for x in m[5].split(",")]) for m in re.findall(r"\n  (\w+) = \{ key = \"(\w+)\", r = ([\d.]+), rmax = [\d.]+, h = ([\d.]+).*?\n    lods = \{ H = \{ c = \{ ([^}]*) \}, s = \{ ([^}]*) \}", meta)}
sc = trimesh.load(ROOT + "/models/rocks/rocks.glb"); out = []
for k, (key, r, h, c, s) in sorted(K.items()):
    nm = [n for n in sc.graph.nodes_geometry if n.startswith(f"P_{key}__H")][0]; T, g = sc.graph[nm]; m = sc.geometry[g].copy(); m.apply_transform(T); m.apply_scale(1 / 0.28)   # 米 → 格
    b = m.bounds; m.apply_translation(-(b[0] + b[1]) / 2); assert np.allclose(b[1] - b[0], s, atol=0.6), (k, b[1] - b[0], s); m.apply_translation(c)   # 占地中心、地面为原点
    R = max(abs(m.bounds[0][0]), abs(m.bounds[1][0]), abs(m.bounds[0][2]), abs(m.bounds[1][2])) + 1; u = (np.arange(N) + 0.5) / N * 2 * R - R; X, Z = np.meshgrid(u, u, indexing="ij")
    # 一格里打九条线取第二高的：细的尖不丢、单根毛刺不要
    H = np.full((9, N, N), -9.0); q = 2 * R / N / 3
    for i in range(9):
        o = np.stack([X + (i % 3 - 1) * q, np.full_like(X, m.bounds[1][1] + 5), Z + (i // 3 - 1) * q], -1).reshape(-1, 3); p, ray, _ = m.ray.intersects_location(o, np.tile([0, -1.0, 0], (len(o), 1)), multiple_hits=False); H[i].reshape(-1)[ray] = p[:, 1]
    H = np.sort(H, 0)[-2]; top = H.max(); d = np.where(H > 0.02 * top, np.clip(np.round(H / top * 254) + 1, 1, 255), 0).astype(np.uint8)
    out.append(f'  {k} = {{ R = {R:.2f}, top = {top:.2f}, d = "{base64.b64encode(d.tobytes()).decode()}" }},'); print(k, "R %.1f 高 %.1f 占 %d%%" % (R, top, 100 * (d > 0).mean()))
open(ROOT + "/src/ReplicatedStorage/RockRelief.lua", "w", encoding="utf-8").write("--!optimize 2\n-- 自动生成（tools/models/rockrelief.py），别手改：七种石头（RockMeta.lua，models/rocks 的实物扫描）的高度图——\n--   d：n × n 个字节（先 x 后 z），0 没有石头，1～255 = 离地 0～top 格；盖住中心往外 ±R 格\nreturn { n = %d,\n%s\n}\n" % (N, "\n".join(out)))
