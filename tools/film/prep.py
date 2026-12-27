"""把游戏模型整理成电影资产（法线、合并、绑定点、材质、逐节履带），存成 prefab/*.blend + *.npz。
用法：FILM=<工作目录> python prep.py 99a t90m j20 z10 z21 props"""
import bpy, bmesh, numpy as np, os, sys, math
sys.path.insert(0, os.path.dirname(__file__)); from nodes import *
from mathutils import Matrix, Vector
REPO = os.path.abspath(os.path.dirname(__file__)+"/../.."); F = os.environ["FILM"]; OUT = F+"/assets/prefab"; os.makedirs(OUT, exist_ok=True)
S = 1/2.8

def reset(): bpy.ops.wm.read_factory_settings(use_empty=True)
def load(p):
    before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=f"{REPO}/models/{p}"); obs = [o for o in bpy.data.objects if o not in before]
    for o in obs:
        if o.type == "MESH":
            if o.data.users > 1: o.data = o.data.copy()
            M = Matrix.Scale(S, 4) @ o.matrix_world; o.data.transform(M); o.parent = None; o.matrix_world = Matrix()
    r = {o.name: o for o in obs if o.type == "MESH"}
    for o in obs:
        if o.type != "MESH": bpy.data.objects.remove(o)
    return r
def fix(o, angle=32, merge=0.0006, recalc=True):
    me = o.data; a = me.attributes.get("custom_normal")
    if a: me.attributes.remove(a)
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=merge)
    if recalc: bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    an = math.radians(angle)
    for f in bm.faces: f.smooth = True
    for e in bm.edges: e.smooth = not (len(e.link_faces) != 2 or e.calc_face_angle(0) > an)
    bm.to_mesh(me); bm.free(); me.update()
def join(obs, name, origin=(0, 0, 0)):
    obs = [o for o in obs if o]; bpy.ops.object.select_all(action="DESELECT")
    for o in obs: o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    if len(obs) > 1: bpy.ops.object.join()
    o = obs[0]; o.name = name; o.data.name = name; o.data.transform(Matrix.Translation(-Vector(origin))); return o
def crisp(im, tag, k=6, up=4):
    """把小尺寸数码迷彩放大成边缘干净的大图：聚类成几种颜色，再按概率放大取最大"""
    import cv2
    w, h = im.size; a = np.empty(w*h*4, np.float32); im.pixels.foreach_get(a); a = a.reshape(h, w, 4)[..., :3]; b = cv2.bilateralFilter(a, 5, 0.12, 2)
    _, lab, cen = cv2.kmeans(b.reshape(-1, 3), k, None, (3, 40, 0.001), 3, cv2.KMEANS_PP_CENTERS); lab = lab.reshape(h, w)
    P = np.stack([cv2.resize((lab == i).astype(np.float32), (w*up, h*up), interpolation=cv2.INTER_CUBIC) for i in range(k)], -1); P = cv2.GaussianBlur(P, (0, 0), up*0.35); idx = P.argmax(-1); r = cen[idx]
    r = cv2.GaussianBlur(r.astype(np.float32), (0, 0), 0.7); o = np.ones((h*up, w*up, 4), np.float32); o[..., :3] = np.clip(r, 0, 1); p = f"{OUT}/{tag}.png"; cv2.imwrite(p, (o[::-1, :, [2, 1, 0]]*255+0.5).astype(np.uint8)); return bpy.data.images.load(p)
def basecol(m):
    """取 glTF 材质的底色贴图或颜色"""
    img = None; rgb = (0.3, 0.3, 0.3); rough = 0.6; metal = 0
    if m and m.node_tree:
        for n in m.node_tree.nodes:
            if n.type == "BSDF_PRINCIPLED":
                rgb = tuple(n.inputs["Base Color"].default_value)[:3]; rough = n.inputs["Roughness"].default_value; metal = n.inputs["Metallic"].default_value
                if n.inputs["Base Color"].is_linked:
                    q = [n.inputs["Base Color"].links[0].from_node]; seen = set()
                    while q:
                        x = q.pop()
                        if x in seen: continue
                        seen.add(x)
                        if x.type == "TEX_IMAGE": img = x.image; break
                        for i in x.inputs:
                            for l in i.links: q.append(l.from_node)
    return img, rgb, rough, metal
def star():
    """八一军徽（红底黄边）"""
    from PIL import Image, ImageDraw
    p = OUT+"/star.png"; N = 1024; im = Image.new("RGBA", (N, N), (0, 0, 0, 0)); d = ImageDraw.Draw(im); c = N/2
    def st(r): return [(c+r*(1 if i % 2 == 0 else 0.382)*math.sin(i*math.pi/5), c*1.03-r*(1 if i % 2 == 0 else 0.382)*math.cos(i*math.pi/5)) for i in range(10)]
    d.polygon(st(500), fill=(214, 176, 92, 255)); d.polygon(st(415), fill=(176, 34, 28, 255)); Y = (214, 176, 92, 255); k = 1.0
    d.line([(c-28, c-78), (c-40, c-40), (c-92, c+18)], fill=Y, width=24); d.line([(c+18, c-84), (c+46, c-30), (c+96, c+18)], fill=Y, width=24); d.line([(c-78, c+70), (c+78, c+70)], fill=Y, width=26)
    im = im.resize((512, 512), Image.LANCZOS); im.save(p); return bpy.data.images.load(p, check_existing=True)
def number(txt, tag):
    from PIL import Image, ImageDraw, ImageFont
    W, H = 768, 384; im = Image.new("RGBA", (W, H), (255, 255, 255, 0)); d = ImageDraw.Draw(im); f = None
    for p in ("/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc"):
        if os.path.exists(p): f = ImageFont.truetype(p, 330); break
    bb = d.textbbox((0, 0), txt, font=f); t = Image.new("RGBA", (bb[2]-bb[0], bb[3]-bb[1]), (255, 255, 255, 0)); ImageDraw.Draw(t).text((-bb[0], -bb[1]), txt, font=f, fill=(255, 255, 255, 255)); im.paste(t.resize((680, 330)), (44, 27)); p = f"{OUT}/{tag}.png"; im.save(p); return bpy.data.images.load(p)
def save(name, extra=()):
    p = f"{OUT}/{name}.blend"; obs = {o for o in bpy.data.objects}
    for im in bpy.data.images:
        if im.packed_file is None and im.source == "FILE" and im.filepath: im.filepath = bpy.path.abspath(im.filepath)
    bpy.data.libraries.write(p, obs | set(extra), fake_user=True, compress=False); print("SAVED", name, {o.name: len(o.data.polygons) for o in obs if o.type == "MESH"}, flush=True)

def tank99():
    reset(); r = load("veh/ztz99a2.glb"); P = "V_ztz99a2__"; g = lambda *k: [r[P+x] for x in k if P+x in r]
    for k in list(r):
        if "__Cav" in k: bpy.data.objects.remove(r.pop(k))
    trk = g(*[f"Body_{i}" for i in range(4, 10)])
    for k, o in r.items():
        if o not in trk: fix(o)
    TUR = (0, 0.191, 1.55); GUN = (0, 1.491, 1.80)
    hull = join(g(*[f"Body_{i}" for i in range(12, 21)], "Inside_1", "Inside_2", "Inside_3", "Inside_4"), "hull"); tur = join(g(*[f"Turret_{i}" for i in range(1, 10)], "Inside_5", "Inside_6", "Inside_7"), "turret", TUR); gun = join(g("Gun_1", "Gun_2"), "gun", GUN)
    for i in range(1, 31):
        o = g(f"W{i:02d}_1", f"W{i:02d}_2"); bb = np.array([v.co for x in o for v in x.data.vertices]); c = (bb.min(0)+bb.max(0))/2; c[0] = bb[:, 0].mean(); w = join(o, f"w{i:02d}", c); w.location = c; w["r"] = float((bb[:, 2].max()-bb[:, 2].min())/2)
    # 履带：每个零件（板 / 销 / 端连器 / 导向齿）按重心投影到履带环上
    from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components; from scipy.spatial import cKDTree; from scipy.interpolate import CubicSpline
    V = []; T = []; n = 0
    for o in trk:
        co = np.empty(len(o.data.vertices)*3, np.float32); o.data.vertices.foreach_get("co", co); t = np.empty(len(o.data.polygons)*3, np.int32); o.data.polygons.foreach_get("vertices", t); V.append(co.reshape(-1, 3)); T.append(t.reshape(-1, 3)+n); n += len(co)//3; bpy.data.objects.remove(o)
    V = np.concatenate(V); T = np.concatenate(T); _, idx, inv = np.unique(np.round(V/2e-4).astype(np.int64), axis=0, return_index=True, return_inverse=True); V = V[idx]; T = inv.reshape(-1)[T]; T = T[(T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 0] != T[:, 2])]; n = len(V)
    e = np.concatenate([T[:, :2], T[:, 1:]]); nc, lab = connected_components(coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), shape=(n, n)), directed=False)
    cnt = np.bincount(lab[T[:, 0]], minlength=nc); q = np.maximum(np.bincount(lab, minlength=nc), 1); C = np.stack([np.bincount(lab, V[:, k], minlength=nc)/q for k in range(3)], 1)
    horn = np.where((cnt >= 18) & (cnt <= 26) & (np.abs(np.abs(C[:, 0])-1.37) < 0.02))[0]; data = {}
    for sd, sg in (("L", -1), ("R", 1)):
        h = C[horn][C[horn][:, 0]*sg > 0][:, 1:]; left = list(range(len(h))); cur = left.pop(int(np.argmin(h[:, 1]*3+np.abs(h[:, 0])))); od = [cur]
        while left: qd = np.array(left); j = int(np.argmin(np.linalg.norm(h[qd]-h[cur], axis=1))); cur = left.pop(j); od.append(cur)
        h = h[od]; h = np.vstack([h, h[:1]])
        if h[3, 0] > h[0, 0]: h = h[::-1]                                     # 底边朝 -Y 走为正方向
        # 稍微磨平，等弧长重采样
        s0 = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(h, axis=0), axis=1))]); cs = CubicSpline(s0, h, bc_type="periodic"); f = cs(np.linspace(0, s0[-1], 4001)); s1 = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(f, axis=0), axis=1))]); Ln = s1[-1]; u = np.linspace(0, Ln, 2001); loop = np.stack([np.interp(u, s1, f[:, k]) for k in (0, 1)], 1)
        from scipy.ndimage import gaussian_filter1d; lp = np.stack([gaussian_filter1d(loop[:-1, k], 8, mode="wrap") for k in (0, 1)], 1); lp = np.vstack([lp, lp[:1]]); tg = np.gradient(np.vstack([lp[-3:-1], lp, lp[1:3]]), axis=0)[2:-2]; ang = np.unwrap(np.arctan2(tg[:, 1], tg[:, 0]))
        comp = np.where((C[:, 0]*sg > 0.9) & (cnt > 8))[0]; keep = np.isin(lab, comp); m = -np.ones(n, np.int64); m[keep] = np.arange(keep.sum()); t = m[T]; t = t[(t >= 0).all(1)]; vv = V[keep]; lb = lab[keep]
        kd = cKDTree(lp[:-1]); _, near = kd.query(C[:, 1:]); si = near[lb]; d = vv[:, 1:]-lp[si]; a = ang[si]; loc = np.stack([d[:, 0]*np.cos(a)+d[:, 1]*np.sin(a), -d[:, 0]*np.sin(a)+d[:, 1]*np.cos(a)], 1)
        data.update({f"x{sd}": vv[:, 0].astype(np.float32), f"loc{sd}": loc.astype(np.float32), f"s{sd}": (si/2000*Ln).astype(np.float32), f"loop{sd}": lp.astype(np.float32), f"ang{sd}": ang.astype(np.float32), f"len{sd}": Ln, f"lb{sd}": lb.astype(np.int32)})
        me = bpy.data.meshes.new("track"+sd); me.from_pydata(vv.tolist(), [], t.tolist()); o = bpy.data.objects.new("track"+sd, me); bpy.context.scene.collection.objects.link(o); fix(o, 35, 0.0) ; print("track", sd, "links", len(od), "loop", round(float(Ln), 3), "tris", len(t), "verts", len(vv), len(me.vertices))
    np.savez(f"{OUT}/99a_track.npz", **data)
    # 材质
    camo = {}
    for m in list(bpy.data.materials):
        im, rgb, ro, me = basecol(m); nm = m.name
        if "sdsd" in nm and im:
            if im.name not in camo: camo[im.name] = crisp(im, "99a_camo_"+str(len(camo)))
            paint(m, base_img=camo[im.name], rough=0.78, dust=0.62, wear=0.75)
        elif "Type-99tank" in nm: paint(m, base_rgb=(0.075, 0.085, 0.045), rough=0.78, dust=0.6)
        elif "133009" in nm: paint(m, base_rgb=(0.05, 0.055, 0.035), rough=0.6, dust=0.65)
        elif "Color_J13" in nm or "Shiny" in nm: glass(m)
        elif "A07" in nm: paint(m, base_rgb=(0.35, 0.012, 0.01), rough=0.25, dust=0.35, wear=0, bevel=0)
        elif "D0" in nm: paint(m, base_rgb=(0.45, 0.40, 0.22), rough=0.25, dust=0.35, wear=0, bevel=0)
        else: paint(m, base_rgb=(0.05, 0.05, 0.05), rough=0.7, dust=0.5)
    wh = bpy.data.materials.new("99a_wheel"); im = list(camo.values())[0]; paint(wh, base_rgb=(0.085, 0.10, 0.055), rough=0.78, dust=0.95, flat_dust=0.55, wear=0.8, grime=1.0); rb = bpy.data.materials.new("99a_rubber"); paint(rb, base_rgb=(0.022, 0.021, 0.02), rough=0.78, dust=1.0, flat_dust=0.42, wear=0, bevel=0, spec=0.25); tk = bpy.data.materials.new("99a_track"); paint(tk, base_rgb=(0.075, 0.066, 0.058), rough=0.46, metal=0.55, dust=1.0, flat_dust=0.40, wear=1.0, bevel=0.006, grime=0.8)
    for o in bpy.data.objects:
        if o.name[0] == "w" and o.name[1:].isdigit():
            for sl in o.material_slots: sl.material = rb if (sl.material and "Color_007" in sl.material.name) else wh
        if o.name.startswith("track"): o.data.materials.clear(); o.data.materials.append(tk)
    # 三个车号：炮塔材质各一份
    base = [m for m in tur.data.materials]
    for num in ("101", "102", "103"):
        t2 = tur if num == "101" else tur.copy()
        if t2 is not tur: t2.data = tur.data.copy(); bpy.context.scene.collection.objects.link(t2)
        t2.name = "turret"+num; t2.data.name = "turret"+num
        for i, m in enumerate(base):
            if m and "sdsd" in m.name and "sdsd_0" not in m.name:
                im = [x for k, x in camo.items()][0]; q = bpy.data.materials.new("99a_tur"+num); paint(q, base_img=im, star=(star(), (0.965, 0.335, 0.56)), rough=0.78, dust=0.62, wear=0.75, decal=(number(num, "num"+num), (-1.05-TUR[1]+0.191, 2.02-TUR[2], 0.92, 0.36)), zlow=(0.15-TUR[2], 1.25-TUR[2])); t2.data.materials[i] = q
    # 天线
    for nm, x, y in (("antL", -1.02, -1.55), ("antR", 1.02, -1.55)):
        bpy.ops.mesh.primitive_cone_add(vertices=8, radius1=0.011, radius2=0.004, depth=2.3, location=(0, 0, 0)); a = bpy.context.object; a.data.transform(Matrix.Translation((0, 0, 1.15))); a.name = nm; a.data.name = nm; m = bpy.data.materials.new("ant"); paint(m, base_rgb=(0.02, 0.022, 0.018), rough=0.5, dust=0.2, wear=0, bevel=0); a.data.materials.append(m)
        bpy.ops.mesh.primitive_cylinder_add(vertices=14, radius=0.045, depth=0.16, location=(0, 0, 0.08)); c = bpy.context.object; c.data.materials.append(m); a = join([a, c], nm); a.location = (x-TUR[0], y-TUR[1], 2.29-TUR[2])
    save("99a")

def generic(key, path, groups, piv, hide=("__Int", "__Cav"), mats=None, camo=()):
    reset(); r = load(path)
    for k in list(r):
        if any(h in k for h in hide): bpy.data.objects.remove(r.pop(k))
    for o in r.values(): fix(o, 34)
    done = set()
    for nm, test in groups:
        obs = [o for k, o in r.items() if k not in done and test(k.split("__")[-1])]; done |= {k for k, o in r.items() if o in obs}
        if obs: join(obs, nm, piv.get(nm, (0, 0, 0)))
    mats(); save(key)

def t90m():
    def mats():
        for m in list(bpy.data.materials):
            im, rgb, ro, me = basecol(m)
            lum = sum(rgb)/3
            if im and im.size[0] > 16: paint(m, base_img=im, rough=0.68, dust=0.70, wear=0.6)
            else: paint(m, base_rgb=tuple(min(0.5, max(0.02, c)) for c in rgb), rough=0.65, dust=0.65, wear=0.4)
    generic("t90m", "veh/t90m.glb", [("gun", lambda k: k.startswith("Gun")), ("turret", lambda k: k.startswith(("Turret", "Rws"))), ("hull", lambda k: True)], {"turret": (0.007, -0.1225, 1.529), "gun": (-0.0336, 0.704, 1.985)}, mats=mats)
def air_paint(m, rgb, img=None, rough=0.5, metal=0.0, line=0.5, top=(1, 1, 1), coat=0.0, scale=1.0):
    """飞机漆面：分块色差 + 面板缝 + 油污，按机体坐标投影"""
    T, b, out = fresh(m); geo = T.n("ShaderNodeNewGeometry"); tc = T.n("ShaderNodeTexCoord"); O = tc.outputs["Object"]; P = T.sep(O)
    if img is not None: col = T.img(img, tc.outputs["UV"]).outputs["Color"]
    else: r = T.n("ShaderNodeRGB"); r.outputs[0].default_value = (*rgb, 1); col = r.outputs[0]
    br = T.n("ShaderNodeTexBrick"); T.L(T.comb(P[1], T.add(T.m("ABSOLUTE", P[0]), T.mul(P[2], 0.9)), 0), br.inputs["Vector"]); br.inputs["Scale"].default_value = 1.0*scale; br.inputs["Mortar Size"].default_value = 0.006*scale; br.inputs["Mortar Smooth"].default_value = 0.2; br.inputs["Brick Width"].default_value = 1.25; br.inputs["Row Height"].default_value = 0.62; br.inputs["Color1"].default_value = (0.93, 0.93, 0.93, 1); br.inputs["Color2"].default_value = (1.05, 1.05, 1.05, 1); br.inputs["Mortar"].default_value = (0.55, 0.55, 0.55, 1); br.offset = 0.37
    n = T.noise(O, 0.9, 5, 0.65); n2 = T.noise(T.comb(T.mul(P[0], 6), T.mul(P[1], 0.5), T.mul(P[2], 6)), 1.0, 4, 0.6)
    col = T.mix(line, col, T.mix(1.0, col, br.outputs["Color"], "MULTIPLY")); col = T.mix(T.mul(T.ss(n2, 0.5, 0.8), 0.28), col, tuple(c*0.55 for c in rgb) if img is None else (0.03, 0.03, 0.03)); hs = T.n("ShaderNodeHueSaturation"); T.L(col, hs.inputs["Color"]); T.L(T.ss(n, 0.3, 0.7, 0.88, 1.08), hs.inputs["Value"]); T.L(hs.outputs[0], b.inputs["Base Color"])
    T.L(T.ss(n, 0.3, 0.7, rough-0.07, rough+0.08), b.inputs["Roughness"]); b.inputs["Metallic"].default_value = metal; b.inputs["Coat Weight"].default_value = coat
    bp = T.n("ShaderNodeBump"); bp.inputs["Strength"].default_value = 0.25; bp.inputs["Distance"].default_value = 0.004; T.L(br.outputs["Fac"], bp.inputs["Height"]); bp.invert = True; T.L(bp.outputs[0], b.inputs["Normal"])
def j20():
    def mats():
        # 调色板微调：荧光绿编队灯 → 淡灰绿，金黄喷口 → 深色烧蚀金属，白色整流罩 → 机身灰
        for im in bpy.data.images:
            if "paint" not in im.name or im.size[0] != 56: continue
            a = np.array(im.pixels[:], np.float32).reshape(-1, 4); c = a[:, :3]; g = (c[:, 1] > 0.8) & (c[:, 0] < 0.6); y = (np.abs(c-np.array([0.44, 0.40, 0.28])) < 0.04).all(1); w = (np.abs(c-np.array([0.59, 0.58, 0.56])) < 0.03).all(1); a[g, :3] = (0.47, 0.50, 0.45); a[y, :3] = (0.235, 0.215, 0.20); a[w, :3] = (0.38, 0.40, 0.41); im.pixels[:] = a.ravel(); im.update(); im.pack(); print("palette", g.sum(), y.sum(), w.sum())
        for m in list(bpy.data.materials):
            im, rgb, ro, me = basecol(m); k = m.name; lum = sum(rgb)/3
            if "Glass" in k: glass(m, (0.05, 0.035, 0.012), 1.0, 0.03)
            elif "bay_white" in k or "bay_rib" in k: air_paint(m, (0.55, 0.56, 0.54), rough=0.5, line=0.2)
            elif "duct" in k or "well" in k: air_paint(m, (0.10, 0.10, 0.10), rough=0.6)
            elif im and im.size[0] > 16: air_paint(m, rgb, img=im, rough=0.42, metal=0.15)
            elif lum > 0.02 and max(rgb)-min(rgb) < 0.12: air_paint(m, tuple(c*0.62 for c in rgb) if lum > 0.25 else rgb, rough=0.42, metal=0.2, line=0.85)
            print("J20 mat", k, [round(c, 3) for c in rgb], "rough", round(ro, 2), "metal", round(me, 2), "img", im.size[:] if im else None)
    generic("j20", "air/j20.glb", [("bayL", lambda k: k.startswith("BayM1")), ("bayR", lambda k: k.startswith("BayM2")), ("canopy", lambda k: k.startswith("Canopy")), ("body", lambda k: True)], {"bayL": (-0.78, 0, 1.30), "bayR": (0.78, 0, 1.30)}, hide=("__Int", "__Cav", "__Gear"), mats=mats)
def heli(key, rot, trot):
    def mats():
        for m in list(bpy.data.materials):
            im, rgb, ro, me = basecol(m)
            if "glass" in m.name: glass(m, (0.01, 0.014, 0.016))
            elif im: paint(m, base_img=im, rough=0.55, dust=0.12, wear=0.2, zlow=(-3, -2), bevel=0)
            else: paint(m, base_rgb=rgb, dust=0.1, bevel=0)
    generic(key, f"air/{key}.glb", [("rotor", lambda k: k.startswith("Rotor")), ("trotor", lambda k: k.startswith("TRotor")), ("body", lambda k: True)], {"rotor": rot, "trotor": trot}, mats=mats)
def props():
    reset(); r = load("stores/stores.glb"); by = {}
    for k, o in r.items(): fix(o, 40); by.setdefault(k.split("__")[0][2:], []).append(o)
    keep = ("ls6", "akd10", "fl90", "hydra", "s8", "pl15", "pl10", "hf90", "mk82", "mk84", "yj91", "kd88")
    for k, obs in by.items():
        if k not in keep:
            for o in obs: bpy.data.objects.remove(o)
            continue
        bb = np.array([v.co for x in obs for v in x.data.vertices]); c = (bb.min(0)+bb.max(0))/2; o = join(obs, k, c); print("prop", k, np.round(bb.max(0)-bb.min(0), 2))
    for m in list(bpy.data.materials):
        im, rgb, ro, me = basecol(m)
        if "Glass" in m.name or "Dome" in m.name: glass(m)
        else: paint(m, base_rgb=tuple(min(0.30, c*0.55) for c in rgb), rough=0.5, dust=0.1, wear=0.2, bevel=0, zlow=(-9, -8))
    save("props")
for a in sys.argv[1:]:
    if a == "99a": tank99()
    elif a == "t90m": t90m()
    elif a == "j20": j20()
    elif a == "z10": heli("z10", (-0.02, 1.15, 3.6), (0.58, -6.62, 3.0))
    elif a == "z21": heli("z21", (0, 3.05, 3.6), (0.4, -6.42, 3.6))
    elif a == "props": props()
