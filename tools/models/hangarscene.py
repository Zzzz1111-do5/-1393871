"""机库厂房（HangarSet.lua 搭的那套布景）→ Blender 场景：形状照零件，材质换成扫描的真材质（Poly Haven，CC0），光用 Cycles 算。
  python hangarscene.py look <set.json> <材质目录> <出图.png> [w=960 spp=64 yaw= pitch= dist= veh=包.art]      只看样子
set.json 由 tools/mock/hangardump.lua 导出；坐标：Roblox（格，+Y 上）→ Blender（米，+Z 上）：(x, −z, y) / 2.8"""
import sys, os, json, math, struct, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
S = 1 / 2.8; B = lambda P: np.stack([P[..., 0], -P[..., 2], P[..., 1]], -1) * S
lin = lambda c: np.where(np.asarray(c, float) <= .04045, np.asarray(c, float) / 12.92, ((np.asarray(c, float) + .055) / 1.055) ** 2.4)
# 材质：贴图、一张多少米、颜色跟零件走几成（0 = 只用贴图自己的颜色）、粗糙度倍数
TEX = dict(
    floor=("hangar_concrete_floor", 4.0, 0.35, 0.8), conc=("concrete_floor_worn_001", 3.0, 0.7, 1.0), wallconc=("concrete_wall_008", 2.7, 0.7, 1.0), dado=("painted_concrete", 2.0, 0.9, 0.9), brick=("factory_brick", 1.5, 0.45, 1.0),
    siding=("box_profile_metal_sheet", 2.0, 0.8, 1.0), roof=("corrugated_iron_02", 2.7, 0.6, 1.0), rust=("rust_coarse_01", 1.6, 0.35, 1.0), wood=("wood_planks_dirt", 1.6, 0.6, 1.0), plank=("weathered_brown_planks", 1.6, 0.55, 1.0),
    plate=("metal_plate", 0.5, 0.7, 1.0), grate=("metal_grate_rusty", 0.5, 0.4, 1.0), door=("painted_metal_shutter", 2.0, 0.85, 1.0), yard=("concrete_pavement", 3.6, 0.6, 1.0), cont=("green_metal_rust", 2.0, 0.85, 1.0))
# 用扫描模型换掉的零件（Poly Haven，CC0）：原来那几样不画，照它们的位置摆模型
DROP = {"Drum", "DrumRib", "DrumLid", "DrumBung", "Crate", "CrateLid", "CrateBand", "CrateGrip", "CrateLatch", "Cart", "Drawer", "DrawerPull", "CartTop", "CartRim", "Caster", "CartBar", "Drill", "DrillGrip", "Wrench", "Gas", "GasNeck", "GasValve", "Gauge", "GasBase", "GasFrame", "GasWheel", "GasStrap", "GasGrip",
        "RackBox", "RackCan", "Vice", "ViceJaw", "ViceBar", "LampShade", "LampCap", "LampRod", "LampBulb", "BenchBox", "Bin", "Stain"}
def places(L):
    """→ [(模型, 位置 xyz 格, 绕竖轴转多少度, 每个轴放大几倍, 颜色 (色相挪, 饱和, 明度) 或 None)]"""
    r = np.random.default_rng(11); O = []; put = lambda n, x, y, z, yaw=0.0, s=1.0, hsv=None: O.append((n, (float(x), float(y), float(z)), float(yaw), (s,) * 3 if np.isscalar(s) else tuple(s), hsv)); G = {}
    for p in L: G.setdefault(p["n"], []).append(p)
    yaw_of = lambda p: math.degrees(math.atan2(-p["cf"][9], p["cf"][3]))      # 局部 X 轴在地面上指哪（R 的第一列）
    OLIVE_ = (-.33, .62, .62); 
    for p in G.get("Drum", []):
        x, y, z = p["cf"][:3]; red = p["c"][0] > p["c"][2] * 1.8
        if abs(p["cf"][6]) < .5: put("Barrel_01:lie", x, y - .86, z, yaw_of(p)); continue      # 倒着的一只
        put("Barrel_01" if red else "barrel_03", x, y - 1.22, z, r.uniform(0, 360), 1.0, None if red or p["c"][2] > p["c"][0] * 1.2 else OLIVE_)
    for i, p in enumerate(G.get("Crate", [])):
        x, y, z = p["cf"][:3]; l = p["s"][0]; green = p["c"][1] > p["c"][0]; n = "old_military_crate:a" if green else "wooden_military_crate"; put(n, x, y - .56, z, yaw_of(p) + (180 if r.random() < .5 else 0), (l * S, 1.12 * S, 1.22 * S), None)      # 倍数是外框（米）：下面按模型自己的大小换算
    for p in G.get("Cart", []):
        x, y, z = p["cf"][:3]; yw = yaw_of(p); k = len([1 for o in O if o[0] in ("tool_cart", "industrial_storage_cart")])
        put(("tool_cart", "industrial_storage_cart", "tool_cart")[k % 3], x, 0, z, yw, .95 if k % 3 != 1 else .72); (put("metal_tool_chest", x, .965 * .95 * 2.8, z, yw, .9) if k % 3 != 1 else None)
    for p in G.get("GasBase", []): put("portable_welding_cart", p["cf"][0], 0, p["cf"][2], yaw_of(p) + 180)
    for p in G.get("RackBox", []):
        x, y, z = p["cf"][:3]; h = p["s"][1]; n = ("cardboard_box_01", "cardboard_box_01", "plastic_crate_02", "wooden_crate_01", "metal_toolbox")[r.integers(5)]; put(n, x, y - h / 2, z, yaw_of(p) + r.choice([0, 90, 180]) + r.uniform(-6, 6), r.uniform(.85, 1.1))
    for p in G.get("RackCan", []): put("metal_jerrycan_green" if r.random() < .7 else "metal_jerrycan", p["cf"][0], p["cf"][1] - p["s"][0] / 2 if p["t"] == "Cylinder" else p["cf"][1] - p["s"][1] / 2, p["cf"][2], r.uniform(0, 360), .95)
    for p in G.get("Vice", []): put("bench_vice_01", p["cf"][0], 2.6, p["cf"][2], yaw_of(p) + 90)
    for p in G.get("LampShade", []): x, y, z = p["cf"][:3]; put("hanging_industrial_lamp", x, y - 1.9, z, r.uniform(0, 360), 2.1)
    # 车边上添的
    for q in (("old_military_compressor", -27, 0, -24, 58), ("portable_generator", 23.5, 0, -17, 20), ("metal_jerrycan_green", 20.6, 0, -15.6, 35), ("metal_jerrycan_green", 20.2, 0, -14.4, 70), ("metal_jerrycan", 21.4, 0, -14.2, 10), ("ammo_box", -30.6, 0, -13.4, 25), ("ammo_box", -30.1, 0, -12.6, 80), ("ammo_box", -30.9, 0, -12.3, 130), ("hand_truck", -36, 0, 62, 200),
              ("metal_stool_01", -88.6, 0, -2, 0), ("drill_press_01", -92.4, 2.6, 41, 90), ("metal_office_desk", -88, 0, 62, 90), ("metal_stool_01", -83.6, 0, 62, 0), ("utility_box_01", -93.6, 0, -55, 90), ("utility_box_01", 93.6, 0, 6, -90), ("propane_tank", -41, 0, 7.5, 30), ("propane_tank", -42.7, 0, 6.2, 200), ("wooden_crate_02", -89.5, 0, 16, 90), ("wooden_crate_02", -89.3, 1.3, 16.2, 86), ("metal_toolbox", -27.5, 0, 30.5, 140), ("metal_toolbox", 18.2, 0, 1.5, -40)): put(q[0], q[1], q[2], q[3], q[4])
    for i in range(6): put("old_tyre:lie", -48 + (i % 2) * .15, (i % 6) * .165 * 2.8, 66 + (i % 3) * .1, r.uniform(0, 360))
    for i in range(4): put("old_tyre:lie", -45.6, i * .165 * 2.8, 67.6, r.uniform(0, 360))
    put("rusted_wheel_rim_01", -46.4, 0, 63.4, 20); return O
def key(p):
    """这个零件用哪种材质"""
    n, m = p["n"], p["m"]
    if m == "Neon": return "neon"
    if m == "Glass": return "glass"
    if n in ("Line",): return "line"
    if n == "Floor": return "floor"
    if n in ("Dado", "DadoStrip", "EndDado", "EndStrip"): return "dado"
    if n in ("Siding", "EndTop", "ShedRoof"): return "siding"
    if n == "Roof": return "roof"
    if n in ("Door", "RollDoor"): return "door"
    if n in ("Yard", "YardSub", "YardRamp"): return "yard"
    if n in ("Cont", "ContDoor"): return "cont"
    if n in ("Drain", "DrainBar"): return "grate"
    return {"Concrete": "conc", "Brick": "brick", "CorrodedMetal": "rust", "Wood": "wood", "WoodPlanks": "plank", "DiamondPlate": "plate", "Metal": "paint", "Rubber": "rubber", "Fabric": "cloth", "Leather": "cloth", "Cardboard": "card", "Sand": "sand", "Sandstone": "sand"}.get(m, "plastic")
def cyl(n):
    a = np.arange(n) * 2 * math.pi / n; c = np.stack([np.zeros(n), np.cos(a), np.sin(a)], 1) * 0.5; c2 = np.roll(c, -1, 0); l, r = np.array([-.5, 0, 0]), np.array([.5, 0, 0]); T = []; N = []; U = []
    na = c * 2; nb = c2 * 2; u0 = np.arange(n) / n; u1 = u0 + 1 / n
    for tri, nn, uu in (((c + l, c + r, c2 + r), (na, na, nb), ((u0, 0), (u0, 1), (u1, 1))), ((c + l, c2 + r, c2 + l), (na, nb, nb), ((u0, 0), (u1, 1), (u1, 0)))): T.append(np.stack(tri, 1)); N.append(np.stack(nn, 1)); U.append(np.stack([np.stack([a, np.full(n, b)], 1) for a, b in uu], 1))
    side = len(T) * n
    for s in (l, r): z = np.broadcast_to(s, (n, 3)); q = (z, c + s, c2 + s) if s[0] < 0 else (z, c2 + s, c + s); T.append(np.stack(q, 1)); N.append(np.broadcast_to(np.sign(s) + 0.0, (n, 3, 3)).copy()); U.append(np.stack([x[:, 1:] for x in q], 1))
    return np.concatenate(T), np.concatenate(N), np.concatenate(U), side
def ball(n=20, m=12):
    P = lambda i, j: np.array([math.sin(math.pi * j / m) * math.cos(2 * math.pi * i / n), math.cos(math.pi * j / m), math.sin(math.pi * j / m) * math.sin(2 * math.pi * i / n)]); T = []
    for i in range(n):
        for j in range(m): a, b, c, d = P(i, j), P(i + 1, j), P(i + 1, j + 1), P(i, j + 1); T += ([(a, b, c)] if j else []) + ([(a, c, d)] if j < m - 1 else [])
    T = np.array(T); return T * 0.5, T.copy()
BOX = np.array([[[x, y, z] for y, z in q] for x, q in ((-.5, ((-.5, -.5), (-.5, .5), (.5, .5), (.5, -.5))), (.5, ((-.5, .5), (-.5, -.5), (.5, -.5), (.5, .5))))]
    + [[[a, y, b] for a, b in q] for y, q in ((-.5, ((-.5, -.5), (.5, -.5), (.5, .5), (-.5, .5))), (.5, ((-.5, .5), (.5, .5), (.5, -.5), (-.5, -.5))))] + [[[a, b, z] for a, b in q] for z, q in ((-.5, ((.5, -.5), (-.5, -.5), (-.5, .5), (.5, .5))), (.5, ((-.5, -.5), (.5, -.5), (.5, .5), (-.5, .5))))])
WEDGE = [[(-.5, -.5, -.5), (.5, -.5, -.5), (.5, -.5, .5), (-.5, -.5, .5)], [(-.5, -.5, .5), (.5, -.5, .5), (.5, .5, .5), (-.5, .5, .5)], [(.5, -.5, -.5), (-.5, -.5, -.5), (-.5, .5, .5), (.5, .5, .5)], [(-.5, -.5, -.5), (-.5, -.5, .5), (-.5, .5, .5)], [(.5, -.5, .5), (.5, -.5, -.5), (.5, .5, .5)]]
def geom(p, rng):
    """一个零件 → 三角 (n,3,3)（世界，格）、法线、贴图坐标（米）"""
    s = np.array(p["s"]); c = np.array(p["cf"]); R = c[3:].reshape(3, 3); o = c[:3]
    if p["t"] == "Ball" or p.get("egg"): T, N = ball(); L = T * s; N = N / s; U = np.stack([L[..., 0] + L[..., 2] * 0.3, L[..., 1]], -1) * S
    elif p["t"] == "Cylinder":
        d = max(s[1], s[2]); n = 32 if d > 4 else (24 if d > 1 else (14 if d > 0.4 else 8)); T, N, U, k = cyl(n); L = T * s; N = N.copy(); U = U.copy(); U[:k] = U[:k][..., ::-1] * np.array([s[0], math.pi * d]) * S; U[k:] = U[k:] * d * S
    else:
        F = BOX if p["t"] == "Block" else WEDGE; T = []; 
        for q in F: q = np.array(q); T.append(q[[0, 1, 2]]); (T.append(q[[0, 2, 3]]) if len(q) == 4 else None)
        T = np.array(T); L = T * s; g = np.cross(L[:, 1] - L[:, 0], L[:, 2] - L[:, 0]); g /= np.linalg.norm(g, axis=1, keepdims=True) + 1e-12; N = np.repeat(g[:, None], 3, 1); ax = np.abs(g).argmax(1); uv = {0: (2, 1), 1: (0, 2), 2: (0, 1)}; U = np.stack([L[i][:, uv[a]] for i, a in enumerate(ax)]) * S
    N = N @ R.T; N /= np.linalg.norm(N, axis=-1, keepdims=True) + 1e-12; W = L @ R.T + o
    if p["n"] in ("Floor", "Yard", "Sand"): U = W[..., [0, 2]] * S + rng.integers(0, 4, 2) * 1.37
    else: U = U + rng.random(2) * 7
    return W, N, U
def build(L, drop=()):
    """全部零件 → {材质: (三角, 法线, 贴图坐标, 颜色)}"""
    rng = np.random.default_rng(5); D = {}
    for p in L:
        if p["tr"] > 0.97 or p["n"] in drop or "decal" in p: continue
        W, N, U = geom(p, rng); D.setdefault(key(p), []).append((W, N, U, np.broadcast_to(np.array(p["c"], float), (len(W), 3)), p))
    return {k: tuple(np.concatenate([q[i] for q in v]) for i in range(4)) for k, v in D.items()}
def blender(D, texdir, bevel=True):
    import bpy
    bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene; O = {}
    def image(n, k, cs): im = bpy.data.images.load(f"{texdir}/{n}_{k}.jpg", check_existing=True); im.colorspace_settings.name = cs; return im
    def material(k):
        M = bpy.data.materials.new(k); M.use_nodes = True; nt = M.node_tree; b = nt.nodes["Principled BSDF"]; ln = nt.links.new; new = nt.nodes.new
        def math_(op, a, c=None, d=None): q = new("ShaderNodeMath"); q.operation = op; [(ln(x, q.inputs[i]) if hasattr(x, "links") else q.inputs[i].__setattr__("default_value", x)) for i, x in enumerate((a, c, d)) if x is not None]; return q.outputs[0]
        def mix(f, a, c, mode="MIX"): q = new("ShaderNodeMix"); q.data_type = "RGBA"; q.blend_type = mode; q.clamp_result = False; [(ln(x, q.inputs[i]) if hasattr(x, "links") else q.inputs[i].__setattr__("default_value", x)) for i, x in ((0, f), (6, a), (7, c))]; return q.outputs[2]
        tint = new("ShaderNodeVertexColor"); tint.layer_name = "tint"; uv = new("ShaderNodeUVMap"); uv.uv_map = "m"; geo = new("ShaderNodeNewGeometry")
        def noise(sc_, det=4.0, rough=0.6): q = new("ShaderNodeTexNoise"); q.inputs["Scale"].default_value = sc_; q.inputs["Detail"].default_value = det; q.inputs["Roughness"].default_value = rough; ln(geo.outputs["Position"], q.inputs["Vector"]); return q.outputs[0]
        def ramp(x, a, c): q = new("ShaderNodeMapRange"); q.interpolation_type = "SMOOTHSTEP"; ln(x, q.inputs[0]); q.inputs[1].default_value, q.inputs[2].default_value = a, c; return q.outputs[0]
        if k == "neon": e = new("ShaderNodeEmission"); ln(tint.outputs[0], e.inputs[0]); e.inputs[1].default_value = 9.0; ln(e.outputs[0], nt.nodes["Material Output"].inputs[0]); return M
        if k == "glass":
            t = new("ShaderNodeBsdfTransparent"); t.inputs[0].default_value = (.80, .85, .84, 1); d = new("ShaderNodeBsdfDiffuse"); d.inputs[0].default_value = (.5, .5, .46, 1); g = new("ShaderNodeBsdfGlossy"); g.inputs[1].default_value = .08; m1 = new("ShaderNodeMixShader"); ln(math_("MULTIPLY", ramp(noise(1.4), .35, .8), .34), m1.inputs[0]); ln(t.outputs[0], m1.inputs[1]); ln(d.outputs[0], m1.inputs[2]); m2 = new("ShaderNodeMixShader"); m2.inputs[0].default_value = .05; ln(m1.outputs[0], m2.inputs[1]); ln(g.outputs[0], m2.inputs[2]); ln(m2.outputs[0], nt.nodes["Material Output"].inputs[0]); return M
        bev = None
        if bevel: bv = new("ShaderNodeBevel"); bv.samples = 4; bv.inputs[0].default_value = 0.012; bev = bv.outputs[0]
        ao = new("ShaderNodeAmbientOcclusion"); ao.samples = 4; ao.inputs["Distance"].default_value = 0.5; dirt = math_("MULTIPLY", math_("SUBTRACT", 1.0, ramp(ao.outputs[1], .25, .95)), ramp(noise(3.0), .25, .75))
        if k in TEX:
            n, size, pull, rk = TEX[k]; mp = new("ShaderNodeMapping"); mp.inputs["Scale"].default_value = (1 / size,) * 3; ln(uv.outputs[0], mp.inputs[0]); T = {}
            for q, cs in (("d", "sRGB"), ("n", "Non-Color"), ("r", "Non-Color"), ("m", "Non-Color")):
                if os.path.exists(f"{texdir}/{n}_{q}.jpg"): t = new("ShaderNodeTexImage"); t.image = image(n, q, cs); ln(mp.outputs[0], t.inputs[0]); T[q] = t.outputs[0]
            import cv2; mean = lin(cv2.imread(f"{texdir}/{n}_d.jpg")[..., ::-1] / 255.).reshape(-1, 3).mean(0); norm = mix(1.0, T["d"], tuple(1 / np.maximum(mean, .02)) + (1,), "MULTIPLY"); col = mix(pull, T["d"], mix(1.0, norm, tint.outputs[0], "MULTIPLY"))
            r = math_("MULTIPLY", T["r"], rk); nm = new("ShaderNodeNormalMap"); nm.uv_map = "m"; nm.inputs[0].default_value = 1.0; ln(T["n"], nm.inputs[1]); ln(nm.outputs[0], b.inputs["Normal"]); (ln(T["m"], b.inputs["Metallic"]) if "m" in T and k in ("grate", "plate") else None)
            if k == "floor":      # 大块深浅、磨光的走道
                v = ramp(noise(.12, 3), .3, .7); col = mix(1.0, col, mix(v, (.74, .73, .71, 1), (1.12, 1.10, 1.06, 1)), "MULTIPLY"); r = math_("MULTIPLY", r, math_("ADD", .55, math_("MULTIPLY", ramp(noise(.35, 5), .35, .65), .55)))
        else:
            base = tint.outputs[0]; v = noise(2.2, 5); col = mix(1.0, base, mix(v, (.72, .72, .72, 1), (1.22, 1.22, 1.22, 1)), "MULTIPLY"); r = math_("ADD", {"paint": .38, "plastic": .4, "rubber": .75, "cloth": .85, "card": .8, "sand": .95, "line": .55}.get(k, .6), math_("MULTIPLY", v, .22))
            if k == "paint" and bev is not None:      # 棱角上磨掉漆，露出钢
                dt = new("ShaderNodeVectorMath"); dt.operation = "DOT_PRODUCT"; ln(bev, dt.inputs[0]); ln(geo.outputs["Normal"], dt.inputs[1]); edge = math_("MULTIPLY", math_("SUBTRACT", 1.0, ramp(dt.outputs["Value"], .80, .995)), ramp(noise(9.0, 6, .7), .42, .62)); col = mix(edge, col, (.30, .285, .27, 1)); ln(math_("MULTIPLY", edge, .8), b.inputs["Metallic"])
            if k == "line": col = mix(math_("MULTIPLY", ramp(noise(6.0, 8, .72), .46, .60), .9), col, (.16, .155, .145, 1))
            if bev is not None: ln(bev, b.inputs["Normal"])
        col = mix(math_("MULTIPLY", dirt, .62), col, mix(1.0, col, (.42, .36, .29, 1), "MULTIPLY")); ln(col, b.inputs["Base Color"]); ln(r, b.inputs["Roughness"]); return M
    for k, (P, N, U, C) in D.items():
        me = bpy.data.meshes.new(k); n = len(P); me.vertices.add(n * 3); me.vertices.foreach_set("co", B(P).astype(np.float32).reshape(-1)); me.loops.add(n * 3); me.loops.foreach_set("vertex_index", np.arange(n * 3, dtype=np.int32)); me.polygons.add(n); me.polygons.foreach_set("loop_start", np.arange(0, n * 3, 3, dtype=np.int32)); me.update()
        l = me.uv_layers.new(name="m"); l.data.foreach_set("uv", U.astype(np.float32).reshape(-1)); a = me.color_attributes.new("tint", "FLOAT_COLOR", "CORNER"); a.data.foreach_set("color", np.concatenate([np.repeat(lin(C), 3, 0), np.ones((n * 3, 1))], 1).astype(np.float32).reshape(-1)); me.normals_split_custom_set(np.stack([N[..., 0], -N[..., 2], N[..., 1]], -1).reshape(-1, 3).tolist()); o = bpy.data.objects.new(k, me); sc.collection.objects.link(o); me.materials.append(material(k)); O[k] = o
    return sc, O
def add_props(sc, L, phdir, low=None):
    """把扫描模型摆进场景；low：{模型: 减过面的网格} 时用它"""
    import bpy; from mathutils import Matrix, Vector
    PX, LIB = places(L), {}
    def lib(n):
        if n in LIB: return LIB[n]
        b, tag = (n.split(":") + [""])[:2]; old = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=f"{phdir}/{b}/{b}.gltf"); bpy.context.view_layer.update(); new = [o for o in bpy.data.objects if o not in old]; ms = [o for o in new if o.type == "MESH" and not o.name.startswith("Icosphere")]
        if tag == "a": ms = [o for o in ms if o.name.endswith("_a") and "cloth" not in o.name]      # 一个文件里两只箱子：要盖着盖的那只
        dg = bpy.context.evaluated_depsgraph_get(); T = []
        for o in ms: me = o.data.copy(); me.transform(o.matrix_world); T.append(me)
        [bpy.data.objects.remove(o, do_unlink=True) for o in new]; P = np.concatenate([np.array([v.co for v in m.vertices]) for m in T]); lo, hi = P.min(0), P.max(0)
        M = Matrix.Translation(-Vector(((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, lo[2]))); [m.transform(M) for m in T]
        if tag == "lie": R = Matrix.Rotation(math.pi / 2, 4, "X" if b.startswith("old_tyre") else "Y"); [m.transform(R) for m in T]; P = np.concatenate([np.array([v.co for v in m.vertices]) for m in T]); lo, hi = P.min(0), P.max(0); [m.transform(Matrix.Translation(-Vector(((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, lo[2])))) for m in T]
        LIB[n] = (T, hi - lo); return LIB[n]
    HS = {}; made = []
    for i, (n, pos, yaw, sc_, hsv) in enumerate(PX):
        T, size = lib(n); s = np.array(sc_)
        if n in ("old_military_crate:a", "wooden_military_crate"): s = np.array([sc_[0], sc_[2], sc_[1]]) / size if size[0] > size[1] else np.array([sc_[2], sc_[0], sc_[1]]) / size      # 外框 → 倍数（Blender 的 Z 朝上）
        else: s = np.array([sc_[0], sc_[2], sc_[1]])
        extra = 0 if size[0] > size[1] or n not in ("old_military_crate:a", "wooden_military_crate") else 90
        for me in T:
            if hsv:
                k = (me.name, hsv)
                if k not in HS:
                    m2 = me.copy()
                    for j, mt in enumerate(m2.materials):
                        mt = mt.copy(); nt = mt.node_tree; b = next(x for x in nt.nodes if x.type == "BSDF_PRINCIPLED"); inp = b.inputs["Base Color"]; h = nt.nodes.new("ShaderNodeHueSaturation"); h.inputs[0].default_value = (.5 + hsv[0]) % 1.0; h.inputs[1].default_value = hsv[1]; h.inputs[2].default_value = hsv[2]; (nt.links.new(inp.links[0].from_socket, h.inputs[4]) if inp.links else None); nt.links.new(h.outputs[0], inp); m2.materials[j] = mt
                    HS[k] = m2
                me = HS[k]
            o = bpy.data.objects.new(f"P{i}_{n}", me); o.matrix_world = Matrix.Translation(Vector(B(np.array(pos)))) @ Matrix.Rotation(math.radians(yaw + extra), 4, "Z") @ Matrix.Diagonal((*s, 1)); sc.collection.objects.link(o); made.append((i, n, o))
    return PX, made
def light(sc, L, hdr, el=23.6, az=0.0, sun=11.0, sky=1.6, lamps=1.0):
    """上午的太阳从 +X 那排高窗照进来（az：从 +X 往 −Z 转多少度）+ 天光 + 厂房里的灯"""
    import bpy; from mathutils import Vector
    w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True; nt = w.node_tree; e = nt.nodes.new("ShaderNodeTexEnvironment"); e.image = bpy.data.images.load(hdr); mn = nt.nodes.new("ShaderNodeMix"); mn.data_type = "RGBA"; mn.blend_type = "DARKEN"; mn.inputs[0].default_value = 1; mn.inputs[7].default_value = (2.2, 2.2, 2.4, 1); nt.links.new(e.outputs[0], mn.inputs[6]); nt.links.new(mn.outputs[2], nt.nodes["Background"].inputs[0]); nt.nodes["Background"].inputs[1].default_value = sky
    l = bpy.data.lights.new("sun", "SUN"); l.energy = sun; l.angle = math.radians(0.6); l.color = (1, .86, .68); o = bpy.data.objects.new("sun", l); sc.collection.objects.link(o); a, h = math.radians(az), math.radians(el); d = Vector((math.cos(a) * math.cos(h), math.sin(a) * math.cos(h), math.sin(h))); o.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    for p in L:
        q = p.get("light")
        if not q: continue
        l = bpy.data.lights.new(p["n"], "SPOT" if q["k"] == "SpotLight" else "POINT"); l.energy = 34 * q["b"] * (q["r"] / 20) ** 1.6 * lamps; l.color = tuple(lin(q["c"])); l.shadow_soft_size = 0.18; o = bpy.data.objects.new(p["n"], l); o.location = Vector(B(np.array(p["cf"][:3]))); sc.collection.objects.link(o)
        if q["k"] == "SpotLight": l.spot_size = math.radians(min(q["a"] + 20, 170)); l.spot_blend = 0.7
def cam(sc, yaw=math.pi - .62, pitch=.15, dist=58, h=3, fov=40, tilt=-3.5, w=960, at=None):
    """机库镜头（HangarStage.lua camCF）"""
    import bpy; from mathutils import Vector, Matrix
    t = np.array(at if at is not None else [0, h, 0], float); e = t + np.array([math.sin(yaw) * math.cos(pitch), math.sin(pitch), math.cos(yaw) * math.cos(pitch)]) * dist; c = bpy.data.cameras.new("c"); c.sensor_fit = "VERTICAL"; c.angle = math.radians(fov); c.clip_end = 4000; o = bpy.data.objects.new("c", c); sc.collection.objects.link(o); d = Vector(B(t) - B(e)); o.location = Vector(B(e)); o.rotation_euler = (d.to_track_quat("-Z", "Y").to_matrix() @ Matrix.Rotation(math.radians(tilt), 3, "X")).to_euler(); sc.camera = o; sc.render.resolution_x, sc.render.resolution_y = w, w * 9 // 16
def shoot(sc, out, spp=64, th=4, ex=0.0, view="AgX"):
    import bpy
    sc.render.engine = "CYCLES"; c = sc.cycles; c.samples = spp; c.use_denoising = True; c.max_bounces = 8; c.diffuse_bounces = 5; c.glossy_bounces = 3; c.transparent_max_bounces = 16; c.sample_clamp_indirect = 6; sc.render.threads_mode = "FIXED"; sc.render.threads = th; sc.view_settings.view_transform = view; sc.view_settings.exposure = ex; sc.render.filepath = out; bpy.ops.render.render(write_still=True)
def vehicle(sc, art, skip_links=True):
    """把打好的车（models/art/*.art）摆在正中，只给预览用"""
    import bpy, zstandard as zs, imgcodec as ic, meshpack as mp
    from vehart import rotm
    unz = lambda b: zs.ZstdDecompressor().decompress(b); b = open(art, "rb").read(); n = struct.unpack_from("<I", b, 3)[0]; J = json.loads(b[7:7 + n]); D = b[7 + n:]; get = lambda r: unz(D[r[0]:r[0] + r[1]]); U, W, F, N, T = mp.dec(get(J["mesh"])); MS = []
    def img(nm, a, cs): h, w = a.shape[:2]; a = a.astype(np.float32); a = a if a.ndim == 3 else np.repeat(a[..., None], 3, -1); im = bpy.data.images.new(nm, w, h, alpha=False, float_buffer=cs != "sRGB"); im.colorspace_settings.name = cs; px = np.ones((h, w, 4), np.float32); px[..., :3] = a[::-1] / 255; im.pixels.foreach_set(px.reshape(-1)); return im
    def mat(nm, t=None, flat=None, al=None):
        M = bpy.data.materials.new(nm); M.use_nodes = True; nt = M.node_tree; q = nt.nodes["Principled BSDF"]
        if flat is not None: q.inputs["Base Color"].default_value = (*lin(np.array(flat) / 255), 1); q.inputs["Roughness"].default_value = .55; (q.inputs["Alpha"].__setattr__("default_value", al) if al is not None else None); return M
        for k, s_, cs in (("c", "Base Color", "sRGB"), ("r", "Roughness", "Non-Color"), ("m", "Metallic", "Non-Color"), ("n", None, "Non-Color")):
            x = nt.nodes.new("ShaderNodeTexImage"); x.image = img(nm + k, t[k], cs)
            if s_: nt.links.new(x.outputs[0], q.inputs[s_])
            else: nm_ = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(x.outputs[0], nm_.inputs[1]); nt.links.new(nm_.outputs[0], q.inputs["Normal"])
        return M
    for i, q in enumerate(J["img"]):
        c = ic.unycc(ic.dec(get(q["c"]))); nn = ic.dec(get(q["n"])); x, y = [np.clip(a, 0, 255) / 127.5 - 1 for a in nn[:2]]; z = np.sqrt(np.maximum(1 - x * x - y * y, 0)); MS.append(mat(f"v{i}", dict(c=c, n=np.stack([x, y, z], -1) * 127.5 + 127.5, r=np.clip(ic.dec(get(q["r"]))[0], 0, 255), m=np.clip(ic.dec(get(q["m"]))[0], 0, 255))))
    I = None
    if "inst" in J: r = get(J["inst"]); k = J["ni"]; I = (np.frombuffer(r, "<u4", k), np.frombuffer(r, "<u2", k, 4 * k), np.stack([np.frombuffer(r, "<i2", k, 6 * k + 2 * k * j) for j in range(3)], 1) / 32767, np.stack([np.frombuffer(r, "<f4", k, 12 * k + 4 * k * j) for j in range(3)], 1))
    PP = {}
    def add(nm, P, Nn, Tt, M):
        me = bpy.data.meshes.new(nm); n = len(P); g = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]); P = P + (g / (np.linalg.norm(g, axis=1, keepdims=True) + 1e-12))[:, None] * 0.0015; me.vertices.add(n * 3); me.vertices.foreach_set("co", B(P).astype(np.float32).reshape(-1)); me.loops.add(n * 3); me.loops.foreach_set("vertex_index", np.arange(n * 3, dtype=np.int32)); me.polygons.add(n); me.polygons.foreach_set("loop_start", np.arange(0, n * 3, 3, dtype=np.int32)); me.update(); uv = np.stack([Tt[..., 0], 1 - Tt[..., 1]], -1); me.uv_layers.new(name="u").data.foreach_set("uv", uv.astype(np.float32).reshape(-1)); me.normals_split_custom_set(np.stack([Nn[..., 0], -Nn[..., 2], Nn[..., 1]], -1).reshape(-1, 3).tolist()); me.materials.append(M); o = bpy.data.objects.new(nm, me); sc.collection.objects.link(o)
    for p in J["parts"]:
        if (p.get("p") or {}).get("k") == "era" or p["g"] == "Link": continue
        P = [U[W[F[a:a + n]]] for a, n in p["f"]]; Nn = [N[F[a:a + n]] for a, n in p["f"]]; Tt = [T[F[a:a + n]] for a, n in p["f"]]
        if "i" in p:
            for j in range(p["i"][0], sum(p["i"])): x, y, z = I[2][j]; R = rotm((x, y, z, math.sqrt(max(0, 1 - x * x - y * y - z * z)))); f = F[I[0][j]:I[0][j] + I[1][j]]; P.append(U[W[f]] @ R.T + I[3][j]); Nn.append(N[f] @ R.T); Tt.append(T[f])
        P, Nn, Tt = map(np.concatenate, (P, Nn, Tt)); PP.setdefault(p["g"], []).append((p, P, Nn, Tt)); add(p["n"], P, Nn, Tt, MS[p["at"]] if "at" in p else mat(p["n"], flat=p["col"], al=p.get("a")))
    for w, r in (J.get("wheel") or {}).items():
        X = PP.get(r["r"], []); 
        if not X: continue
        lo = np.min([x[1].reshape(-1, 3).min(0) for x in X], 0); hi = np.max([x[1].reshape(-1, 3).max(0) for x in X], 0); c0 = (lo + hi) / 2; s_ = np.array([-1, 1, -1]) if r.get("fl") else np.ones(3)
        for p, P, Nn, Tt in X: add(w + p["n"], (P - c0) * s_ + np.array(r["c"]), Nn * s_, Tt, MS[p["at"]] if "at" in p else mat(p["n"], flat=p["col"]))
if __name__ == "__main__" and sys.argv[1] == "look":
    src, tex, out = sys.argv[2:5]; o = dict(a.split("=", 1) for a in sys.argv[5:]); L = json.load(open(src)); D = build(L, DROP if "ph" in o else ()); print({k: len(v[0]) for k, v in D.items()}, sum(len(v[0]) for v in D.values()), flush=True); sc, O = blender(D, tex); (add_props(sc, L, o["ph"]) if "ph" in o else None); (vehicle(sc, o["veh"]) if "veh" in o else None); light(sc, L, o["hdr"], az=float(o.get("az", 12)), sun=float(o.get("sun", 11)), sky=float(o.get("sky", 1.6))); cam(sc, yaw=float(o.get("yaw", math.pi - .62)), pitch=float(o.get("pitch", .15)), dist=float(o.get("dist", 58)), w=int(o.get("w", 960)))
    shoot(sc, out, int(o.get("spp", 64)), int(o.get("th", 4)), float(o.get("ex", 0)))
