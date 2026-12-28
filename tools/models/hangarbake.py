"""机库厂房打包：形状照 HangarSet.lua 的布景，材质换成扫描的真材质，光照用 Cycles 算好、按小块写进材质的染色里（客户端 HangarArt.lua 装）。
  python hangarbake.py <工作目录> [spp=512] [steps=props,bake,pack]      工作目录里要有 set.json（tools/mock/hangardump.lua 导出）、tex/、ph/（Poly Haven 的材质和模型，CC0）、sky.hdr
  为什么这么做：引擎里没有光照贴图，网格的顶点颜色也不和 PBR 材质相乘；材质的染色（SurfaceAppearance.Color）是乘的——所以把每个面切成几格见方的小块，
  Cycles 算出每一小块收到多少光（太阳直射的那份不算，留给引擎，车的影子才是真的），同样深浅的小块并成一个网格，染成那个深浅。
  输出 models/art/set_hangar.art：头 VA1 + JSON{ img 几套材质、parts 一组组、models 道具、place 道具摆哪、keep 照旧用零件的（玻璃、灯管、污渍）} + 数据"""
import sys, os, json, math, struct, numpy as np, cv2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hangarscene as H, imgcodec as ic, meshpack as mp
from hangarscene import S, B, lin
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); UVQ = 1 / 4096
unlin = lambda c: np.where(np.asarray(c) <= .0031308, np.asarray(c) * 12.92, 1.055 * np.maximum(np.asarray(c), 1e-9) ** (1 / 2.4) - .055)
HULL = {"Roof", "Siding", "WallBrick", "Pier", "Lintel", "Dado", "DadoStrip", "Sill", "EndBrick", "EndTop", "EndDado", "EndStrip", "Door", "DoorBeam"}      # 墙和屋顶：网格只画里面那一层，背后留着原来的零件挡太阳
BARS = {"WinBar", "WinPatch"}      # 窗格子照旧用零件（影子要从外面投进来），颜色按收到的光调
outside = lambda p: p["cf"][2] > 159.9 or p["n"] in ("Sand", "Hill")      # 门外的院子：照旧（HangarSet.lua 的 yard）
# ---------------------------------------------------------------- 1 布景切成小块
def smax(k, c):
    """这种材质切多大一块（格）"""
    if k == "floor": return 3.0 if abs(c[0]) < 44 and abs(c[2]) < 50 else 6.0
    return dict(brick=5.0, dado=6.0, siding=8.0, roof=9.0, conc=6.0, wallconc=6.0, door=7.0, yard=26.0, cont=9.0, line=6.0, sand=1e9).get(k, 12.0)
def patches(L):
    """→ 三角 P N U、每个三角的材质号 / 小块号，每小块：中心、两条半边、法线、颜色、材质"""
    rng = np.random.default_rng(5); PP = []; NN = []; UU = []; TK = []; Q = []; keys = []; PI = []; pi_ = {id(p): i for i, p in enumerate(L)}; OWN = []
    def patch(k, P, N, U, c, a, b, n, col, lift=0.0):
        """P (t,3,3)…；c a b 采光照的那一片（世界，格）"""
        if k not in keys: keys.append(k)
        TK.append(np.full(len(P), len(Q))); OWN.append(PI[-1]); PP.append(P); NN.append(N); UU.append(U); Q.append((keys.index(k), *(c + n * (0.012 + lift)), *a, *b, *n, *col))
    for p in L:
        if p["tr"] > 0.97 or p["n"] in H.DROP or "decal" in p or outside(p): continue
        k = {"plate": "grate", "plank": "wood"}.get(H.key(p), H.key(p))
        if k in ("neon", "glass"): continue
        PI.append(pi_[id(p)])
        s = np.array(p["s"]); cf = np.array(p["cf"]); R = cf[3:].reshape(3, 3); o = cf[:3]; col = lin(np.array(p["c"], float)); W = lambda x: x @ R.T + o; ext = p["n"] in ("Hill", "Sand", "YardSub", "SubFloor")
        if p["t"] == "Ball" or p.get("egg"):
            T, N0 = H.ball(16, 10); P = T * s; N = N0 / s; N /= np.linalg.norm(N, axis=-1, keepdims=True); U = np.stack([P[..., 0] + P[..., 2] * .3, P[..., 1]], -1) * S; g = P.mean(1) / (s / 2); g /= np.linalg.norm(g, axis=1, keepdims=True) + 1e-9
            lab = (np.floor((np.arctan2(g[:, 2], g[:, 0]) / (2 * np.pi) + .5) * 7.999).astype(int)) * 4 + np.clip(((g[:, 1] + 1) * 2).astype(int), 0, 3)
            for q in np.unique(lab): f = lab == q; c = P[f].reshape(-1, 3).mean(0); n = N[f].reshape(-1, 3).mean(0); n /= np.linalg.norm(n) + 1e-9; a = np.cross(n, [0, 1, .01]); a /= np.linalg.norm(a); b = np.cross(n, a); e = min(s) * .12; patch(k, W(P[f]), N[f] @ R.T, U[f], W(c), a @ R.T * e, b @ R.T * e, n @ R.T, col, lift=.06 * min(s))
        elif p["t"] == "Cylinder":
            d = max(s[1], s[2]); L_ = s[0]; n = 28 if d > 4 else (20 if d > 1 else (12 if d > .4 else 7)); a0 = np.arange(n + 1) * 2 * np.pi / n; C = np.stack([np.cos(a0), np.sin(a0)], 1); r = np.array([s[1], s[2]]) / 2; m = max(1, math.ceil(L_ / smax(k, o))); xs = np.linspace(-L_ / 2, L_ / 2, m + 1); g = max(1, n // 6 if d < 1 else n // 10)      # 一小块占几条边
            off = rng.random(2) * 3
            for i in range(0, n, g):
                for j in range(m):
                    T = []; Nn = []; Uu = []
                    for q in range(i, min(i + g, n)):
                        A, D_ = C[q], C[q + 1]; v = lambda x, c: np.array([x, c[0] * r[0], c[1] * r[1]]); na, nd = np.array([0, *A]), np.array([0, *D_]); uv = lambda x, t: ((x + L_ / 2) * S + off[0], t / n * math.pi * d * S + off[1]); x0, x1 = xs[j], xs[j + 1]
                        T += [(v(x0, A), v(x1, A), v(x1, D_)), (v(x0, A), v(x1, D_), v(x0, D_))]; Nn += [(na, na, nd), (na, nd, nd)]; Uu += [(uv(x0, q), uv(x1, q), uv(x1, q + 1)), (uv(x0, q), uv(x1, q + 1), uv(x0, q + 1))]
                    am = (a0[i] + a0[min(i + g, n)]) / 2; nm = np.array([0, math.cos(am), math.sin(am)]); c = np.array([(xs[j] + xs[j + 1]) / 2, nm[1] * r[0], nm[2] * r[1]]); ta = np.array([(xs[j + 1] - xs[j]) * .45, 0, 0]); tb = np.array([0, -nm[2], nm[1]]) * min(r) * .25; T, Nn, Uu = np.array(T), np.array(Nn), np.array(Uu)
                    patch(k, W(T), Nn @ R.T, Uu, W(c), ta @ R.T, tb @ R.T, nm @ R.T, col)
            for sx in (-1, 1):
                v = np.stack([np.full(n + 1, sx * L_ / 2), C[:, 0] * r[0], C[:, 1] * r[1]], 1); z = np.array([sx * L_ / 2, 0, 0]); T = np.stack([np.broadcast_to(z, (n, 3)), v[:-1] if sx > 0 else v[1:], v[1:] if sx > 0 else v[:-1]], 1); nn = np.array([float(sx), 0, 0]); patch(k, W(T), np.broadcast_to(nn, T.shape) @ R.T, T[..., 1:] * S + off, W(z), np.array([0, r[0] * .6, 0]) @ R.T, np.array([0, 0, r[1] * .6]) @ R.T, nn @ R.T, col)
        elif p["t"] == "Wedge":
            for q in H.WEDGE:
                q = np.array(q) * s; g = np.cross(q[1] - q[0], q[2] - q[0]); g /= np.linalg.norm(g) + 1e-9; T = q[[[0, 1, 2]] + ([[0, 2, 3]] if len(q) == 4 else [])]; ax = np.abs(g).argmax(); u = {0: (2, 1), 1: (0, 2), 2: (0, 1)}[ax]; c = q.mean(0); patch(k, W(T), np.broadcast_to(g, T.shape) @ R.T, T[..., list(u)] * S, W(c), (q[1] - q[0]) * .2 @ R.T, (q[-1] - q[0]) * .2 @ R.T, g @ R.T, col)
        else:
            off = rng.random(2) * 5
            for q in H.BOX:
                q = q * s; e1, e2 = q[1] - q[0], q[3] - q[0]; l1, l2 = np.linalg.norm(e1), np.linalg.norm(e2); n = np.cross(e1, e2); n /= np.linalg.norm(n) + 1e-12; ax = np.abs(n).argmax(); u = list({0: (2, 1), 1: (0, 2), 2: (0, 1)}[ax]); m = 1e9 if ext else smax(k, o); n1, n2 = max(1, math.ceil(l1 / m)), max(1, math.ceil(l2 / m)); wn = n @ R.T
                if ext and wn[1] < .5 and p["n"] != "Hill": continue
                for i in range(n1):
                    for j in range(n2):
                        v = np.array([q[0] + e1 * (i + x) / n1 + e2 * (j + y) / n2 for x, y in ((0, 0), (1, 0), (1, 1), (0, 1))]); T = v[[[0, 1, 2], [0, 2, 3]]]; w = W(T); U = (w[..., [0, 2]] * S) if p["n"] in ("Floor", "Yard", "Sand", "Line") else T[..., u] * S + off; patch(k, w, np.broadcast_to(wn, T.shape), U, W(v.mean(0)), e1 / n1 * .47 @ R.T, e2 / n2 * .47 @ R.T, wn, col)
    Q = np.array(Q); A = dict(P=np.concatenate(PP), N=np.concatenate(NN), U=np.concatenate(UU), t=np.concatenate(TK), q=Q, keys=np.array(keys), own=np.array(OWN)); return A
def cull(L, A, log=print):
    """在厂房里哪儿都看不见的小块不要（底面、贴着墙的面、墙外侧）：往厂房里 160 个点连线"""
    import trimesh; from trimesh.ray.ray_pyembree import RayMeshIntersector as RI
    T = A["P"]; g = np.linalg.norm(np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]), axis=1) > 1e-9; T = T[g]; ray = RI(trimesh.Trimesh(T.reshape(-1, 3), np.arange(len(T) * 3).reshape(-1, 3), process=False)); r = np.random.default_rng(3); V = np.stack([r.uniform(-88, 88, 160), r.uniform(1.5, 52, 160), r.uniform(-116, 148, 160)], 1); q = A["q"]; C, a, b, n = q[:, 1:4], q[:, 4:7], q[:, 7:10], q[:, 10:13]; vis = np.zeros(len(q), bool)
    for v in V:
        for du, dv in ((0, 0), (.9, .9), (-.9, -.9), (.9, -.9), (-.9, .9)):
            i = np.where(~vis)[0]
            if not len(i): break
            o = C[i] + a[i] * du + b[i] * dv + n[i] * .02; d = v - o; l = np.linalg.norm(d, axis=1); f = (d * n[i]).sum(1) > 0; i, o, d, l = i[f], o[f], d[f] / l[f][:, None], l[f]
            if not len(i): continue
            loc, ir, _ = ray.intersects_location(o, d, multiple_hits=False); h = np.full(len(i), 1e9); h[ir] = np.linalg.norm(loc - o[ir], axis=1); vis[i[h >= l - .05]] = True
    m = np.cumsum(vis) - 1; f = vis[A["t"]]; log(f"看得见的小块 {vis.sum()} / {len(q)}，面 {f.sum()} / {len(f)}", flush=True); return dict(P=A["P"][f], N=A["N"][f], U=A["U"][f], t=m[A["t"][f]], q=q[vis], keys=A["keys"], own=A["own"][vis])
# ---------------------------------------------------------------- 2 道具：减面、贴图缩到 512、四个一张图集
BUDGET = {"old_military_crate:a": 900, "wooden_military_crate": 900, "old_military_compressor": 3600, "portable_generator": 3000, "Barrel_01": 760, "Barrel_01:lie": 760, "barrel_03": 700, "cardboard_box_01": 260, "plastic_crate_02": 460, "metal_jerrycan_green": 640, "metal_jerrycan": 640, "wooden_crate_01": 420, "wooden_crate_02": 420, "metal_toolbox": 700, "hanging_industrial_lamp": 700, "old_tyre:lie": 420, "ammo_box": 420}
def props(wd, names, log=print):
    import bpy; from vehart import simplify, cc
    M = {}
    for n in names:
        bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene; h = {}; b = n.split(":")[0]
        # 借 add_props 里认模型那一段：摆一个在原点
        H_places = H.places; H.places = lambda L: [(n, (0, 0, 0), 0.0, (1, 1, 1), None)]; keepn = n in ("old_military_crate:a", "wooden_military_crate")
        try: PX, made = H.add_props(sc, [], f"{wd}/ph")
        finally: H.places = H_places
        P = []; N = []; U = []; img = {}
        for _, _, o in made:
            me = o.data; me.calc_loop_triangles(); lt = np.array([t.loops for t in me.loop_triangles]); vi = np.array([l.vertex_index for l in me.loops]); co = np.array([v.co for v in me.vertices]); nn = np.array([c.vector for c in me.corner_normals]); uv = np.array([d.uv for d in me.uv_layers[0].data]); P.append(co[vi[lt]]); N.append(nn[lt]); U.append(uv[lt])
            for m in me.materials: img.setdefault(m.name.split(".")[0], None)
        P, N, U = map(np.concatenate, (P, N, U))
        if keepn: size = P.reshape(-1, 3).max(0) - P.reshape(-1, 3).min(0)
        P = np.stack([P[..., 0], P[..., 2], -P[..., 1]], -1) / S; N = np.stack([N[..., 0], N[..., 2], -N[..., 1]], -1); U = np.stack([U[..., 0], 1 - U[..., 1]], -1); U = U - np.floor(U.reshape(-1, 2).min(0) + 1e-6); n0 = len(P); bud = BUDGET.get(n, 2600); w = np.unique(np.round(P.reshape(-1, 3) / 1e-3).astype(np.int64), axis=0, return_inverse=True)[1].reshape(-1, 3); lab, k = cc(w); hi = np.full((k, 3), -1e9); lo = np.full((k, 3), 1e9); [np.maximum.at(hi[:, j], np.repeat(lab, 3), P.reshape(-1, 3)[:, j]) for j in range(3)]; [np.minimum.at(lo[:, j], np.repeat(lab, 3), P.reshape(-1, 3)[:, j]) for j in range(3)]; big = np.linalg.norm(hi - lo, axis=1)[lab]
        for i in range(16):      # 一档档放宽：减面的误差、多小的零碎不要（螺丝、铆钉）
            e = min(.004 * 1.32 ** i, .034); f = big >= (0 if i < 2 else .03 * 1.24 ** i); q = simplify(P[f], N[f], U[f], e, wn=.05)
            if len(q[0]) <= bud: break
        D = f"{wd}/ph/{b}/textures"; F = os.listdir(D); pick = lambda *w: next((f"{D}/{f}" for f in F if any(x in f.lower() for x in w)), None); rd = lambda f, g: cv2.resize(cv2.imread(f, g), (512, 512), interpolation=cv2.INTER_AREA).astype(np.float32); c = rd(pick("diff", "_col"), 1)[..., ::-1]; nm = rd(pick("nor_gl", "nor"), 1)[..., ::-1]; arm = pick("_arm"); a = rd(arm, 1)[..., ::-1] if arm else None; ro = a[..., 1] if arm else rd(pick("rough"), 0); me_ = a[..., 2] if arm else (rd(pick("metal"), 0) if pick("metal") else np.zeros((512, 512), np.float32)); ao = a[..., 0] if arm else np.full((512, 512), 255.)
        log(f"{n:28s} {n0} → {len(q[0])} 面（差 {e * 1000 / 2.8:.0f} 毫米）贴图 {'arm' if arm else '分开'} 坐标 {U.min():.2f}～{U.max():.2f}", flush=True); M[n] = dict(P=q[0], N=q[1], U=q[2], c=c * (ao / 255)[..., None] ** .8, n=nm, r=ro, m=me_, size=(P.reshape(-1, 3).max(0) - P.reshape(-1, 3).min(0)))
    np.save(f"{wd}/props.npy", M, allow_pickle=True); return M
# ---------------------------------------------------------------- 3 每一小块收到多少光
def bake(wd, L, A, spp=512, th=4, log=print):
    """→ 小块的光（线性 RGB，太阳直射不算）、每件道具的光。做法：每块上面贴一片白的小片，占贴图上 2×2 个点，Cycles 烘它收到的漫反射光；小片自己不挡光、别人也看不见它"""
    import bpy
    D = H.build(L, H.DROP); sc, O = H.blender(D, f"{wd}/tex"); PX, made = H.add_props(sc, L, f"{wd}/ph"); H.light(sc, L, f"{wd}/sky.hdr", az=12, sun=13, sky=1.0); q = A["q"]; nq = len(q); C, a, b, n = q[:, 1:4], q[:, 4:7], q[:, 7:10], q[:, 10:13]
    r = np.random.default_rng(2); PC = []; PA = []; PB = []; PN = []; OW = []      # 道具：每件表面上撒 40 个点
    for i, _, o in made:
        me = o.data; me.calc_loop_triangles(); co = np.array([v.co for v in me.vertices]) @ np.array(o.matrix_world.to_3x3()).T + np.array(o.matrix_world.translation); t = co[np.array([x.vertices for x in me.loop_triangles])]; g = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]); ar = np.linalg.norm(g, axis=1); g = g / (ar[:, None] + 1e-12); k = r.choice(len(t), 40, p=ar / ar.sum()); w = r.random((40, 2)); f = w.sum(1) > 1; w[f] = 1 - w[f]; x = t[k, 0] + (t[k, 1] - t[k, 0]) * w[:, :1] + (t[k, 2] - t[k, 0]) * w[:, 1:]; u = np.cross(g[k], [.13, .31, .94]); u /= np.linalg.norm(u, axis=1, keepdims=True); PC.append(x + g[k] * .006); PA.append(u * .004); PB.append(np.cross(g[k], u) * .004); PN.append(g[k]); OW.append(np.full(40, i))
    PC, PA, PB, PN, OW = map(np.concatenate, (PC, PA, PB, PN, OW)); c = np.concatenate([B(C), PC]); a = np.concatenate([B(a), PA]); b = np.concatenate([B(b), PB]); n = np.concatenate([B(n) / S, PN]); m = len(c); W = 2 * math.ceil(math.sqrt(m)); W += W % 2; per = W // 2
    fl = (np.cross(a, b) * n).sum(1) < 0; b[fl] = -b[fl]; v = np.stack([c - a - b, c + a - b, c + a + b, c - a + b], 1); i = np.arange(m); x, y = (i % per) * 2, (i // per) * 2; uv = np.stack([np.stack([x, y], 1), np.stack([x + 2, y], 1), np.stack([x + 2, y + 2], 1), np.stack([x, y + 2], 1)], 1) / W
    me = bpy.data.meshes.new("probe"); me.vertices.add(m * 4); me.vertices.foreach_set("co", v.astype(np.float32).reshape(-1)); me.loops.add(m * 4); me.loops.foreach_set("vertex_index", np.arange(m * 4, dtype=np.int32)); me.polygons.add(m); me.polygons.foreach_set("loop_start", np.arange(0, m * 4, 4, dtype=np.int32)); me.update(); me.uv_layers.new(name="u").data.foreach_set("uv", uv.astype(np.float32).reshape(-1)); o = bpy.data.objects.new("probe", me); sc.collection.objects.link(o)
    M = bpy.data.materials.new("probe"); M.use_nodes = True; nt = M.node_tree; d = nt.nodes.new("ShaderNodeBsdfDiffuse"); d.inputs[0].default_value = (1, 1, 1, 1); nt.links.new(d.outputs[0], nt.nodes["Material Output"].inputs[0]); t = nt.nodes.new("ShaderNodeTexImage"); im = bpy.data.images.new("b", W, W, float_buffer=True, alpha=False); im.colorspace_settings.name = "Non-Color"; t.image = im; nt.nodes.active = t; me.materials.append(M)
    for k in ("camera", "diffuse", "glossy", "transmission", "volume_scatter", "shadow"): setattr(o, "visible_" + k, False)
    sc.render.engine = "CYCLES"; cy = sc.cycles; cy.samples = spp; cy.max_bounces = 10; cy.diffuse_bounces = 8; cy.glossy_bounces = 2; cy.transparent_max_bounces = 24; cy.sample_clamp_indirect = 4; cy.use_denoising = False; sc.render.threads_mode = "FIXED"; sc.render.threads = th; sc.render.bake.margin = 0; bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o; out = []
    sun = bpy.data.objects["sun"]
    for part in ("反弹", "灯和天光"):      # 反弹光（太阳照进来以后来回弹的都在这里）；灯和天光直接照到的。太阳直射的不要，留给引擎
        sun.hide_render = part != "反弹"; cy.samples = spp if part == "反弹" else max(64, spp // 2); bpy.ops.object.bake(type="DIFFUSE", pass_filter={"INDIRECT"} if part == "反弹" else {"DIRECT"}, margin=0, use_clear=True); z = np.empty(W * W * 4, np.float32); im.pixels.foreach_get(z); z = z.reshape(W, W, 4)[..., :3].reshape(per, 2, per, 2, 3); z = z.mean((1, 3)).reshape(-1, 3)[:m]; out.append(z.copy()); log("烘好", part, z.mean(0), flush=True)
    E = out[0] + out[1]; inst = np.array([(lambda x: x[x.sum(1) > 1e-4].mean(0) if (x.sum(1) > 1e-4).any() else np.zeros(3))(E[nq:][OW == i]) for i in range(len(PX))]); np.savez(f"{wd}/light.npz", E=E[:nq], inst=inst); return E[:nq], inst
# ---------------------------------------------------------------- 4 打包
def vnoise(X, f, seed=0, oct=3):
    """三维值噪声（0～1）"""
    r = np.random.default_rng(seed).random((32, 32, 32)); a, w, tot = np.zeros(len(X)), 1.0, 0
    for o in range(oct):
        g = X * f * 2 ** o + 7.3 * o; i = np.floor(g).astype(int); u = g - i; u = u * u * (3 - 2 * u); v = 0
        for dx in (0, 1):
            for dy in (0, 1):
                for dz in (0, 1): v = v + r[(i[:, 0] + dx) % 32, (i[:, 1] + dy) % 32, (i[:, 2] + dz) % 32] * np.where(dx, u[:, 0], 1 - u[:, 0]) * np.where(dy, u[:, 1], 1 - u[:, 1]) * np.where(dz, u[:, 2], 1 - u[:, 2])
        a += v * w; tot += w; w *= .5
    return a / tot
def paint_tile(n=512):
    """漆过的钢板：细小的深浅、磕掉漆的点和划痕（能平铺）。颜色平均是 1（× 零件自己的颜色）"""
    r = np.random.default_rng(4); f = np.fft.fftfreq(n)[:, None] ** 2 + np.fft.fftfreq(n)[None] ** 2; blur = lambda a, s: np.real(np.fft.ifft2(np.fft.fft2(a) * np.exp(-2 * (np.pi * s) ** 2 * f))); z = lambda a: (a - a.mean()) / a.std()
    big, mid, fine = z(blur(r.random((n, n)), 40)), z(blur(r.random((n, n)), 9)), z(blur(r.random((n, n)), 1.2)); chip = np.clip((z(blur(r.random((n, n)), 2.2)) + .5 * mid - 3.1) * 2.5, 0, 1); sc = np.zeros((n, n), np.float32)
    for _ in range(46): x, y, a, l = r.random() * n, r.random() * n, r.normal(.4, .5), r.uniform(8, 60); [cv2.line(sc, (int(x + ox), int(y + oy)), (int(x + ox + math.cos(a) * l), int(y + oy + math.sin(a) * l)), float(r.uniform(.2, .7)), 1, cv2.LINE_AA) for ox in (0, -n) for oy in (0, -n)]
    w = np.clip(chip + sc * .5, 0, 1); d = np.clip(1 + .07 * big + .05 * mid + .03 * fine, .7, 1.3)[..., None] * np.ones(3); d = d * (1 - w[..., None]) + np.array([1.25, 1.12, .98]) * .8 * w[..., None]; h = -w * 1.5 + fine * .06; gx, gy = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * .5, (np.roll(h, 1, 0) - np.roll(h, -1, 0)) * .5; nn = np.stack([-gx, -gy, np.ones_like(h)], -1); nn /= np.linalg.norm(nn, axis=-1, keepdims=True)
    return d, nn * 127.5 + 127.5, np.clip(255 * (.44 + .07 * mid + .05 * big + .22 * w), 60, 255)
MODEL_CELL = 256; TILE = dict(floor=1024)
def pack(wd, out, groups=240, log=print):
    from scipy.cluster.vq import kmeans2
    L = json.load(open(f"{wd}/set.json")); A = np.load(f"{wd}/patches.npy", allow_pickle=True).item(); z = np.load(f"{wd}/light.npz"); E = z["E"]; inst = z["inst"]; ok = np.array([not outside(L[i]) for i in A["own"]]); m_ = np.cumsum(ok) - 1; f_ = ok[A["t"]]; A = dict(A, P=A["P"][f_], N=A["N"][f_], U=A["U"][f_], t=m_[A["t"][f_]], q=A["q"][ok], own=A["own"][ok]); E = E[ok]; q = A["q"]; keys = [str(k) for k in A["keys"]]; M = np.load(f"{wd}/props.npy", allow_pickle=True).item(); PX = H.places(L); lum = lambda c: c @ np.array([.2126, .7152, .0722])
    e1 = np.cross(A["P"][:, 1] - A["P"][:, 0], A["P"][:, 2] - A["P"][:, 0]); area = np.bincount(A["t"], np.linalg.norm(e1, axis=1) / 2, len(q)); mk = q[:, 0].astype(int); C = q[:, 1:4]; base = q[:, 13:16]; fl = (mk == keys.index("floor")) & (q[:, 11] > .9)
    # 一个面上相邻的小块抹匀（同一种材质、朝向一样、在一个平面上的，隔几格以内）：剩下的噪声没了，明暗还在
    from scipy.spatial import cKDTree
    for i, k in enumerate(keys):
        if k not in ("floor", "brick", "dado", "siding", "roof", "conc", "door"): continue
        m = np.where(mk == i)[0]; n_ = q[m, 10:13]; c_ = C[m]; sg = 3.2 if k == "floor" else 4.5; t_ = cKDTree(np.concatenate([c_, n_ * 40, ((c_ * n_).sum(1) * 6)[:, None]], 1)); src = E[m].copy(); d_, j_ = t_.query(t_.data, k=min(14, len(m)), distance_upper_bound=sg * 2.6); w_ = np.where(np.isfinite(d_), np.exp(-(d_ / sg) ** 2), 0); j_ = np.where(np.isfinite(d_), j_, 0); E[m] = (src[j_] * w_[..., None]).sum(1) / w_.sum(1)[:, None]
    E = E * (1 / np.median(lum(E[fl]))); ex = lambda x: np.where(x < .8, x, .8 + .75 * (1 - np.exp(-(x - .8) / .75))); y_ = lum(E); E = E * (ex(y_) / np.maximum(y_, 1e-6))[:, None]; l0 = 1.0; k0 = 1 / np.median(lum(z["E"][ok][fl])); inst = inst * k0; y_ = lum(inst); inst = inst * (ex(y_) / np.maximum(y_, 1e-6))[:, None]      # 地面中位数的光 = 1；门口那种亮好几倍的慢慢收
    log(f"地面的光：一成 {np.percentile(lum(E[fl]), 10):.2f} 九成 {np.percentile(lum(E[fl]), 90):.2f}（中位 1）"); log(f"地面的光：中位 {np.median(lum(E[fl])):.4f}，九成 {l0:.4f}（染色 1 = 这么亮）", flush=True)
    bars = np.array([L[i]["n"] in BARS for i in A["own"]]); vis = ~bars; log(f"窗格子（照旧用零件）的小块 {(~vis).sum()} / {len(q)}")
    n1, n2 = vnoise(C * S, .12, 1), vnoise(C * S, .45, 2, 4); tint = np.zeros((len(q), 3)); tex = []; imgs = []
    for i, k in enumerate(keys):
        m = mk == i; l = E[m] / l0
        if k in H.TEX:
            n, size, pull, rk = H.TEX[k]; d = lin(cv2.imread(f"{wd}/tex/{n}_d.jpg")[..., ::-1] / 255.); mean = d.reshape(-1, 3).mean(0); kk = (1 - pull) + pull * base[m] / np.maximum(mean, .02); r = cv2.imread(f"{wd}/tex/{n}_r.jpg", 0).astype(float) * rk; nn = cv2.imread(f"{wd}/tex/{n}_n.jpg")[..., ::-1].astype(float); mt = cv2.imread(f"{wd}/tex/{n}_m.jpg", 0) if k in ("grate", "plate") and os.path.exists(f"{wd}/tex/{n}_m.jpg") else None
        else: d, nn, r = paint_tile(); size = 2.0; kk = base[m]; mt = None; r = np.clip(r * dict(rubber=1.7, cloth=1.9, card=1.8, sand=2.0, line=1.35).get(k, 1.0), 0, 255)
        if k == "floor": kk = kk * (.76 + .36 * np.clip((n1[m] - .3) / .4, 0, 1))[:, None] * (.88 + .2 * n2[m])[:, None]
        elif k in ("brick", "conc", "yard", "siding", "roof", "door"): kk = kk * (.86 + .28 * n1[m])[:, None]
        t = kk * l; g = float(np.clip(np.percentile(t[vis[m]], 99.3), .05, 40)) if vis[m].any() else 1.0; hi = np.percentile(d, 99.7); g = min(g, 1 / hi) if g * hi > 1 else g; g = max(g, .3); tint[m] = np.clip(t / g, 0, 1); tex.append((k, d * g, nn, r, mt, size)); log(f"  {k:9s} {m.sum():6d} 块 {area[m & vis].sum():9.0f} 平方格 贴图提亮 {g:.2f} 染色中位 {np.median(tint[m & vis]) if (m & vis).any() else 0:.3f}")
    # 一样的贴图并一套（漆、塑料、橡胶……都是同一张，粗糙度不同的另算）
    order = []; idx = {}
    for k, d, nn, r, mt, size in tex:
        kk = k if k in H.TEX else f"flat{int(np.mean(r) // 24)}"; idx[k] = kk
        if kk not in [o[0] for o in order]: order.append((kk, d, nn, r, mt, TILE.get(k, 512)))
    ti = {o[0]: i for i, o in enumerate(order)}; g_ = {k: 1.0 for k in keys}
    first = {}
    for k, d, *_ in tex:      # 并到同一张上的：提亮倍数不一样，差的那份挪到染色里
        a = first.setdefault(idx[k], (k, d.mean())); f = d.mean() / a[1]; tint[mk == keys.index(k)] *= f; tint = np.minimum(tint, 1)
    UV_ = A["U"] / np.array([t[5] for t in tex])[mk[A["t"]]][:, None, None]; mn = np.full((len(q), 2), 1e9); [np.minimum.at(mn, A["t"], UV_[:, j]) for j in range(3)]; UV_ = UV_ - np.floor(mn)[A["t"]][:, None]      # 平铺的坐标每小块挪回零附近（整数格，看不出来），存得小
    # 分组：每套材质里把（颜色的对数）聚成几十种，深浅在两种之间的按噪声轮流给（不出一条条的台阶）
    T = np.array([ti[idx[keys[i]]] for i in mk]); parts = []; tris = []; f0 = 0; rng = np.random.default_rng(9); share = np.array([math.sqrt((area[vis & (T == i)] * 1.0).sum()) * (len(np.unique(np.round(unlin(tint[vis & (T == i)]) * 24).astype(int), axis=0)) ** .5) for i in range(len(order))]); share = np.maximum(9, np.round(share / share.sum() * groups)).astype(int); err = []
    by = np.argsort(A["t"], kind="stable"); st = np.searchsorted(A["t"][by], np.arange(len(q) + 1))
    for i in range(len(order)):
        m = np.where(vis & (T == i))[0]
        if not len(m): continue
        X = np.log(np.maximum(tint[m], .02) + .03); w = np.sqrt(np.minimum(area[m], 60)); k = min(share[i], len(m)); r_ = np.random.default_rng(i); X2 = X[r_.choice(len(m), min(len(m), 9000), p=w / w.sum(), replace=True)]; cen, _ = kmeans2(X2, k, iter=30, minit="++", seed=3); d2 = ((X[:, None] - cen[None]) ** 2).sum(-1); o2 = np.argsort(d2, 1)[:, :2]; a = np.sqrt(d2[np.arange(len(m)), o2[:, 0]]); b = np.sqrt(d2[np.arange(len(m)), o2[:, -1]]); lab = np.where(rng.random(len(m)) < .5 * np.clip(1 - (b - a) / np.maximum(b + a, 1e-6) * 1.6, 0, 1), o2[:, -1], o2[:, 0]); err.append((order[i][0], k, float(np.average(np.abs(np.exp(X - cen[lab]) - 1).mean(1), weights=area[m]))))
        cen = np.log(np.maximum(np.exp(cen) - .03, .002))
        for c in range(k):
            mm = m[lab == c]
            if not len(mm): continue
            f = np.concatenate([by[st[j]:st[j + 1]] for j in mm])
            for j in range(0, len(f), 14000): g = f[j:j + 14000]; v = A["P"][g].reshape(-1, 3); lo, hi = v.min(0), v.max(0); parts.append(dict(n=f"S{len(parts)}", at=i, c=[round(float(x), 3) for x in (lo + hi) / 2], s=[round(float(x), 3) for x in np.maximum(hi - lo, .02)], f=[[f0, len(g)]], col=[int(x) for x in np.round(unlin(np.exp(cen[c])) * 255)])); f0 += len(g); tris.append((A["P"][g], A["N"][g], UV_[g]))
    log("分组", len(parts), "平均误差", [(a, k, f"{e * 100:.1f}%") for a, k, e in err], flush=True)
    # 道具：每种一个网格、贴图 256 见方拼进图集；一件件只记摆哪、染什么颜色
    kinds = sorted({(p[0], p[4]) for p in PX}, key=str); per = 1024 // MODEL_CELL; na = math.ceil(len(kinds) / per ** 2); at = [dict(c=np.zeros((1024, 1024, 3)), n=np.full((1024, 1024, 3), 127.5), r=np.full((1024, 1024), 140.), m=np.zeros((1024, 1024))) for _ in range(na)]; models = []; [a["n"].__setitem__((..., 2), 255) for a in at]; li = lum(inst); f1 = float(np.percentile(li, 97)); log(f"道具收到的光：中位 {np.median(li) / l0:.2f}，最亮 {f1 / l0:.2f}")
    for j, (n, hsv) in enumerate(kinds):
        m = M[n]; a = at[j // per ** 2]; x, y = j % per ** 2 % per * MODEL_CELL, j % per ** 2 // per * MODEL_CELL; rs = lambda im: cv2.resize(im.astype(np.float32), (MODEL_CELL, MODEL_CELL), interpolation=cv2.INTER_AREA); c = lin(np.clip(m["c"], 0, 255) / 255)
        if hsv: h = cv2.cvtColor(c.astype(np.float32), cv2.COLOR_RGB2HSV); h[..., 0] = (h[..., 0] + hsv[0] * 360) % 360; h[..., 1] = np.clip(h[..., 1] * hsv[1], 0, 1); h[..., 2] *= hsv[2]; c = cv2.cvtColor(h, cv2.COLOR_HSV2RGB)
        s_ = slice(y, y + MODEL_CELL), slice(x, x + MODEL_CELL); a["c"][s_] = np.clip(unlin(rs(c)), 0, 1) * 255; a["n"][s_] = rs(m["n"]); a["r"][s_] = rs(m["r"]); a["m"][s_] = rs(m["m"]); U = np.clip(m["U"] % 1.0 if m["U"].max() > 1.05 else m["U"], .004, .996); U = (U * MODEL_CELL + [x, y]) / 1024; v = m["P"].reshape(-1, 3); lo, hi = v.min(0), v.max(0); models.append(dict(n=f"M{j}", at=len(order) + j // per ** 2, c=[round(float(q), 4) for q in (lo + hi) / 2], s=[round(float(q), 4) for q in hi - lo], f=[[f0, len(m["P"])]])); f0 += len(m["P"]); tris.append((m["P"], m["N"], U))
    place = []
    for p, l in zip(PX, inst):
        n, pos, yaw, sc_, hsv = p; size = M[n]["size"] * S; s_ = np.array(sc_, float)      # 外框尺寸给的那几样（弹药箱）换成倍数
        if n in ("old_military_crate:a", "wooden_military_crate"): s_ = np.array([sc_[0], sc_[1], sc_[2]]) / size if size[0] > size[2] else np.array([sc_[2], sc_[1], sc_[0]]) / size; yaw = yaw + (0 if size[0] > size[2] else 90)
        c = unlin(np.clip(l / f1, 0.02, 1)); place.append([kinds.index((n, hsv)), *[round(x, 3) for x in pos], round(yaw % 360, 1), *[round(float(x), 4) for x in s_], *[int(round(float(x) * 255)) for x in c]])
    # 照旧用零件的：玻璃、灯管、污渍
    wl = {}; [wl.setdefault(int(o_), []).append((e_, a_)) for o_, e_, a_ in zip(A["own"][bars], E[bars], area[bars])]
    keep = [dict(k=("glass" if p["m"] == "Glass" else ("neon" if p["m"] == "Neon" else "decal")), t=p["t"], s=[round(x, 3) for x in p["s"]], cf=[round(x, 4) for x in p["cf"]], c=[int(round(x * 255)) for x in p["c"]], tr=p["tr"], **({"d": p["decal"]} if "decal" in p else {})) for p in L if "decal" in p or (p["m"] in ("Glass", "Neon") and p["tr"] < .97 and p["n"] not in H.DROP and not outside(p))]
    for i, p in enumerate(L):
        if p["n"] in HULL and not outside(p): s_ = list(p["s"]); ax = int(np.argmin(s_)); s_[ax] -= .24; keep.append(dict(k="hull", t=p["t"], s=[round(x, 3) for x in s_], cf=[round(x, 4) for x in p["cf"]], c=[int(round(x * 255)) for x in p["c"]], tr=0))
        elif i in wl: w = np.array([x[1] for x in wl[i]]) + 1e-6; l = (np.array([x[0] for x in wl[i]]) * w[:, None]).sum(0) / w.sum(); keep.append(dict(k="part", t=p["t"], s=[round(x, 3) for x in p["s"]], cf=[round(x, 4) for x in p["cf"]], c=[int(round(float(x) * 255)) for x in unlin(np.clip(lin(np.array(p["c"])) * np.clip(l, .08, 1.1), 0, 1))], m=p["m"], tr=0))
    blob = []; off = 0
    def put(b): nonlocal off; blob.append(b); r = [off, len(b)]; off += len(b); return r
    ns = len(parts); cat = lambda T: [np.concatenate([t[i] for t in T]) for i in range(3)]; P, N, U = cat(tris[:ns]); f_ = len(P)
    for m in models: m["f"][0][0] -= f_      # 道具另外一段网格（格子细一倍多）
    J = dict(v=1, kind="set", key="hangar", mesh=put(ic.pack(mp.enc(P, N, U, .01, 1 / 1024))), mesh2=put(ic.pack(mp.enc(*cat(tris[ns:]), .002, UVQ))), parts=parts, models=models, place=place, keep=keep, prop=round(f1 / l0, 4)); J["img"] = []
    def imgs_(c, nn, r, m, sz, q): R = lambda a: cv2.resize(np.asarray(a, np.float32), (sz, sz), interpolation=cv2.INTER_AREA) if a.shape[0] != sz else np.asarray(a, np.float32); h = lambda a, k: cv2.resize(np.asarray(a, np.float32), (sz // k, sz // k), interpolation=cv2.INTER_AREA); J["img"].append(dict(c=put(ic.pack(ic.rgb(np.clip(R(c), 0, 255), q, q - 8))), n=put(ic.pack(ic.raw([R(nn)[..., 0], R(nn)[..., 1]], [ic.table(q - 4)] * 2))), r=put(ic.pack(ic.raw([h(r, 2)], [ic.table(55)]))), m=put(ic.pack(ic.raw([h(m if m is not None else np.zeros((sz, sz))), 4] if False else [h(m if m is not None else np.zeros((sz, sz)), 4)], [ic.table(50)])))))
    for k, d, nn, r, mt, sz in order: imgs_(np.clip(unlin(np.clip(d, 0, 1)), 0, 1) * 255, nn, r, mt, sz, 82)
    for a in at: imgs_(a["c"], a["n"], a["r"], a["m"], 1024, 80)
    j = json.dumps(J, separators=(",", ":")).encode(); open(out, "wb").write(b"VA1" + struct.pack("<I", len(j)) + j + b"".join(blob)); log(f"机库：{len(parts)} 组 {sum(len(t[0]) for t in tris[:len(parts)])} 面，道具 {len(models)} 种 {len(place)} 件 {sum(models[p[0]]['f'][0][1] for p in place)} 面，材质 {len(J['img'])} 套，照旧的零件 {len(keep)}；共 {(off + len(j)) // 1024}K（网格 {J['mesh'][1] // 1024}K + {J['mesh2'][1] // 1024}K）"); return J
# ---------------------------------------------------------------- 5 预览：只用包里的东西，照引擎的算法（环境光一视同仁 + 太阳带影子，没有反弹光）
def view(art, out, wd, veh=None, amb=(.42, .42, .44), sun=1.5, w=1280, spp=48, ex=0.0, L=None, **c):
    import bpy, zstandard as zs; from mathutils import Vector
    bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene; unz = lambda b: zs.ZstdDecompressor().decompress(b); b = open(art, "rb").read(); n = struct.unpack_from("<I", b, 3)[0]; J = json.loads(b[7:7 + n]); D = b[7 + n:]; get = lambda r: unz(D[r[0]:r[0] + r[1]]); im = []
    def img(nm, a, cs): h, w_ = a.shape[:2]; a = a.astype(np.float32); a = a if a.ndim == 3 else np.repeat(a[..., None], 3, -1); x = bpy.data.images.new(nm, w_, h, alpha=False, float_buffer=cs != "sRGB"); x.colorspace_settings.name = cs; px = np.ones((h, w_, 4), np.float32); px[..., :3] = a[::-1] / 255; x.pixels.foreach_set(px.reshape(-1)); return x
    for i, q in enumerate(J["img"]): nn = ic.dec(get(q["n"])); x, y = [np.clip(a, 0, 255) / 127.5 - 1 for a in nn[:2]]; im.append((img(f"c{i}", np.clip(ic.unycc(ic.dec(get(q["c"]))), 0, 255), "sRGB"), img(f"n{i}", np.stack([x, y, np.sqrt(np.maximum(1 - x * x - y * y, 0))], -1) * 127.5 + 127.5, "Non-Color"), img(f"r{i}", np.clip(ic.dec(get(q["r"]))[0], 0, 255), "Non-Color"), img(f"m{i}", np.clip(ic.dec(get(q["m"]))[0], 0, 255), "Non-Color")))
    def shade(nm, col, tex=None, rough=.6, alpha=1.0, emit=0.0):
        M = bpy.data.materials.new(nm); M.use_nodes = True; nt = M.node_tree; ln = nt.links.new; new = nt.nodes.new; o_ = nt.nodes["Material Output"]; b_ = nt.nodes["Principled BSDF"]
        if emit: e = new("ShaderNodeEmission"); e.inputs[0].default_value = (*col, 1); e.inputs[1].default_value = emit; ln(e.outputs[0], o_.inputs[0]); return M
        mx = new("ShaderNodeMix"); mx.data_type = "RGBA"; mx.blend_type = "MULTIPLY"; mx.inputs[0].default_value = 1; mx.inputs[6].default_value = (1, 1, 1, 1); mx.inputs[7].default_value = (*col, 1)
        if tex is not None:
            T = [new("ShaderNodeTexImage") for _ in range(4)]; [t.__setattr__("image", x) for t, x in zip(T, im[tex])]; ln(T[0].outputs[0], mx.inputs[6]); nm_ = new("ShaderNodeNormalMap"); ln(T[1].outputs[0], nm_.inputs[1]); ln(nm_.outputs[0], b_.inputs["Normal"]); ln(T[2].outputs[0], b_.inputs["Roughness"]); ln(T[3].outputs[0], b_.inputs["Metallic"])
        else: b_.inputs["Roughness"].default_value = rough
        ln(mx.outputs[2], b_.inputs["Base Color"]); a2 = new("ShaderNodeMix"); a2.data_type = "RGBA"; a2.blend_type = "MULTIPLY"; a2.inputs[0].default_value = 1; ln(mx.outputs[2], a2.inputs[6]); a2.inputs[7].default_value = (*amb, 1); ln(a2.outputs[2], b_.inputs["Emission Color"]); b_.inputs["Emission Strength"].default_value = 1.0; b_.inputs["Alpha"].default_value = alpha; return M
    def mesh(nm, P, N, T, M):
        me = bpy.data.meshes.new(nm); n = len(P); me.vertices.add(n * 3); me.vertices.foreach_set("co", B(P).astype(np.float32).reshape(-1)); me.loops.add(n * 3); me.loops.foreach_set("vertex_index", np.arange(n * 3, dtype=np.int32)); me.polygons.add(n); me.polygons.foreach_set("loop_start", np.arange(0, n * 3, 3, dtype=np.int32)); me.update(); me.uv_layers.new(name="u").data.foreach_set("uv", np.stack([T[..., 0], 1 - T[..., 1]], -1).astype(np.float32).reshape(-1)); me.normals_split_custom_set(np.stack([N[..., 0], -N[..., 2], N[..., 1]], -1).reshape(-1, 3).tolist()); me.materials.append(M); return me
    link = lambda o: sc.collection.objects.link(o); rgb = lambda c: lin(np.array(c) / 255)
    U, W, F, N, T = mp.dec(get(J["mesh"]))
    for p in J["parts"]: f = np.concatenate([F[a:a + n] for a, n in p["f"]]); link(bpy.data.objects.new(p["n"], mesh(p["n"], U[W[f]], N[f], T[f], shade(p["n"], rgb(p["col"]), p["at"]))))
    U, W, F, N, T = mp.dec(get(J["mesh2"])); MM = [(p, *(lambda f: (U[W[f]], N[f], T[f]))(np.concatenate([F[a:a + n] for a, n in p["f"]]))) for p in J["models"]]; from mathutils import Matrix
    for i, q in enumerate(J["place"]): p, P, Nn, Tt = MM[q[0]]; a = math.radians(q[4]); R = np.array([[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]]); link(bpy.data.objects.new(f"m{i}", mesh(f"m{i}", (P * np.array(q[5:8])) @ R.T + np.array(q[1:4]), Nn @ R.T, Tt, shade(f"m{i}", rgb(q[8:11]), p["at"]))))
    kp = [dict(n="k", t=q["t"], s=q["s"], cf=q["cf"], c=np.array(q["c"]) / 255) for q in J["keep"] if q["k"] in ("hull", "part")]; r = np.random.default_rng(0)
    for q in kp: P, Nn, Tt = H.geom(q, r); link(bpy.data.objects.new("k", mesh("k", P, Nn, Tt, shade("k", lin(q["c"])))))
    for q in J["keep"]:
        if q["k"] in ("neon", "glass"): P, Nn, Tt = H.geom(dict(n="k", t=q["t"], s=q["s"], cf=q["cf"]), r); o = bpy.data.objects.new("g", mesh("g", P, Nn, Tt, shade("g", rgb(q["c"]), emit=1.6) if q["k"] == "neon" else shade("g", rgb(q["c"]) * .6, rough=.1, alpha=.3))); link(o); o.visible_shadow = False
    if L:      # 门外的院子：照旧的零件
        for p in L:
            if outside(p) and p["tr"] < .9 and "decal" not in p: P, Nn, Tt = H.geom(p, r); link(bpy.data.objects.new("y", mesh("y", P, Nn, Tt, shade("y", lin(np.array(p["c"]))))))
    if veh:
        old = set(bpy.data.materials); H.vehicle(sc, veh)
        for m in set(bpy.data.materials) - old: nt = m.node_tree; b_ = nt.nodes["Principled BSDF"]; a2 = nt.nodes.new("ShaderNodeMix"); a2.data_type = "RGBA"; a2.blend_type = "MULTIPLY"; a2.inputs[0].default_value = 1; bc = b_.inputs["Base Color"]; (nt.links.new(bc.links[0].from_socket, a2.inputs[6]) if bc.links else a2.inputs[6].__setattr__("default_value", bc.default_value)); a2.inputs[7].default_value = (*amb, 1); nt.links.new(a2.outputs[2], b_.inputs["Emission Color"]); b_.inputs["Emission Strength"].default_value = 1
    H.light(sc, [], f"{wd}/sky.hdr", az=12, sun=sun * math.pi, sky=1.0); wn = sc.world.node_tree; lp = wn.nodes.new("ShaderNodeLightPath"); bg = wn.nodes["Background"]; m_ = wn.nodes.new("ShaderNodeMath"); m_.operation = "MAXIMUM"; wn.links.new(lp.outputs["Is Camera Ray"], m_.inputs[0]); g_ = wn.nodes.new("ShaderNodeMath"); g_.operation = "MULTIPLY"; wn.links.new(lp.outputs["Is Glossy Ray"], g_.inputs[0]); g_.inputs[1].default_value = .5; wn.links.new(g_.outputs[0], m_.inputs[1]); wn.links.new(m_.outputs[0], bg.inputs[1])
    H.cam(sc, w=w, **c); H.shoot(sc, out, spp, 4, ex, "Standard" if False else "AgX"); return J
if __name__ == "__main__":
    wd = sys.argv[1]; o = dict(a.split("=", 1) for a in sys.argv[2:]); st = o.get("steps", "props,bake,pack").split(","); L = json.load(open(f"{wd}/set.json"))
    if "props" in st: props(wd, sorted({p[0] for p in H.places(L)}))
    if "cut" in st: np.save(f"{wd}/patches.npy", cull(L, patches(L)), allow_pickle=True)
    if "bake" in st: A = np.load(f"{wd}/patches.npy", allow_pickle=True).item(); E, inst = bake(wd, L, A, int(o.get("spp", 512)), int(o.get("th", 4))); print("小块", len(E), "光", np.percentile(E.mean(1), [1, 10, 50, 90, 99]).round(4), "道具", inst.mean(0).round(3))
    if "pack" in st: pack(wd, o.get("out", os.path.join(ROOT, "models", "art", "set_hangar.art")), int(o.get("groups", 240)))
    if "view" in st: view(o.get("out", os.path.join(ROOT, "models", "art", "set_hangar.art")), o["png"], wd, o.get("veh"), w=int(o.get("w", 1280)), spp=int(o.get("spp", 32)), ex=float(o.get("ex", 0)), sun=float(o.get("sun", 1.5)), amb=tuple(float(x) for x in o.get("amb", ".42,.42,.44").split(",")), L=L, **{k: float(o[k]) for k in ("yaw", "pitch", "dist") if k in o})
    if "count" in st: A = patches(L); print("三角", len(A["P"]), "小块", len(A["q"]), {k: int((A["q"][:, 0] == i).sum()) for i, k in enumerate(A["keys"])})
