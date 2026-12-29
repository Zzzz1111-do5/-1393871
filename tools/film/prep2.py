"""第二部片子的载具：T-90M / BMPT（车轮、履带都能走）、铠甲（八个轮子、雷达能转）、侦察机（螺旋桨）、直-10，用给游戏烘好的 4096 贴图，再叠一层近看才有的细节；
99A 用第一部那辆，多做一个 104 号炮塔。
FILM=<工作目录> FILMTEX=<烘好的贴图> python prep2.py t90m bmpt pantsir gj2 z10 99a"""
import bpy, numpy as np, os, sys, math, re, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "../models")); from nodes import *
from mathutils import Vector, Matrix
F = os.environ["FILM"]; OUT = F+"/assets/prefab"; TX = os.environ.get("FILMTEX", F+"/../filmtex"); S = 1/2.8
B3 = lambda P: np.stack([P[..., 0], -P[..., 2], P[..., 1]], -1)       # 游戏坐标（x 右、y 上、z 朝后）→ 影片坐标（x 右、y 前、z 上）

def baked(name, d, dust=0.22, bump=1.0, rough=1.0, micro=1.0):
    """烘好的四张贴图 + 细沙粒、细划痕（贴图一个点约 3 毫米，近景要再细一档）；物体颜色 color 的 RGB 是整车色差，A 是额外落土"""
    m = bpy.data.materials.new(name); T, b, out = fresh(m); tc = T.n("ShaderNodeTexCoord"); uv = tc.outputs["UV"]; O = tc.outputs["Object"]; geo = T.n("ShaderNodeNewGeometry"); im = lambda k, cs: T.img(bpy.data.images.load(f"{d}/{k}.jpg", check_existing=True), uv, cs)
    col = im("c", "sRGB").outputs["Color"]; ob = T.n("ShaderNodeObjectInfo"); n2 = T.noise(O, 38, 4, 0.66); n3 = T.noise(O, 7.0, 4, 0.6, 0.3); n4 = T.noise(O, 150, 2, 0.6); Nz = T.sep(geo.outputs["Normal"])[2]
    col = T.mix(1.0, col, ob.outputs["Color"], "MULTIPLY"); col = T.vm("SCALE", col, scale=T.add(1.0-0.13*micro, T.mul(n2, 0.26*micro)))
    k = T.mul(T.add(T.ss(Nz, 0.2, 0.95, 0.35, 1.0), T.mul(ob.outputs["Alpha"], 0.6)), T.ss(n3, 0.30, 0.72, 0.15, 1.0)); k = T.m("MINIMUM", T.mul(T.mul(k, T.ss(n2, 0.25, 0.75, 0.5, 1.1)), dust), 0.92); dc = T.mix(n4, tuple(c*0.80 for c in DUST), tuple(min(1, c*1.12) for c in DUST)); col = T.mix(k, col, dc)
    T.L(col, b.inputs["Base Color"]); r = T.m("MULTIPLY_ADD", T.sep(im("r", "Non-Color").outputs["Color"])[0], rough, T.mul(T.add(n2, -0.5), 0.16), clamp=True); T.L(T.add(r, T.mul(k, 0.25)), b.inputs["Roughness"]); T.L(T.sep(im("m", "Non-Color").outputs["Color"])[0], b.inputs["Metallic"]); b.inputs["Specular IOR Level"].default_value = 0.30
    nm = T.n("ShaderNodeNormalMap"); T.L(im("n", "Non-Color").outputs["Color"], nm.inputs["Color"]); nm.inputs["Strength"].default_value = 0.9*bump; bp = T.n("ShaderNodeBump"); bp.inputs["Strength"].default_value = 0.16*micro; bp.inputs["Distance"].default_value = 0.004; T.L(T.add(n2, T.mul(n4, 0.6)), bp.inputs["Height"]); T.L(nm.outputs[0], bp.inputs["Normal"]); T.L(bp.outputs[0], b.inputs["Normal"]); return m

def mesh(name, P, UV, mats, mi=None, origin=(0, 0, 0), angle=34, merge=0.0008):
    """三角面（米，影片坐标）→ 焊接、分硬边"""
    import bmesh
    q = np.round(P.reshape(-1, 3)/2e-4).astype(np.int64); _, ix, inv = np.unique(q, axis=0, return_index=True, return_inverse=True); V = P.reshape(-1, 3)[ix]-np.asarray(origin, float); T = inv.reshape(-1, 3); ok = (T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 0] != T[:, 2]); T = T[ok]; me = bpy.data.meshes.new(name); me.from_pydata(V.tolist(), [], T.tolist())
    uv = me.uv_layers.new(name="UVMap"); uv.data.foreach_set("uv", UV[ok].reshape(-1, 2).astype(np.float32).ravel())
    for m in mats: me.materials.append(m)
    if mi is not None: me.polygons.foreach_set("material_index", mi[ok].astype(np.int32))
    bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=merge); an = math.radians(angle)
    for f in bm.faces: f.smooth = True
    for e in bm.edges: e.smooth = not (len(e.link_faces) != 2 or e.calc_face_angle(0) > an)
    bm.to_mesh(me); bm.free(); me.update(); o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o); o.location = origin; return o
def save(name): p = f"{OUT}/{name}.blend"; obs = set(bpy.data.objects); bpy.data.libraries.write(p, obs, fake_user=True, compress=False); print("SAVED", name, {o.name: len(o.data.polygons) for o in obs if o.type == "MESH"}, flush=True)
def gather(kind, key):
    import vehart as V; V.SRC = TX; info, G, P, N, UV, g, n, A = V.gather(kind, key, print); UV = np.stack([UV[..., 0], 1-UV[..., 1]], -1); return V, info, G, B3(P)*S, UV, g
def cc3(P):
    from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
    _, i = np.unique(np.round(P.reshape(-1, 3)/2e-4).astype(np.int64), axis=0, return_inverse=True); T = i.reshape(-1, 3); n = T.max()+1; e = np.concatenate([T[:, :2], T[:, 1:]]); k, l = connected_components(coo_matrix((np.ones(len(e), np.int8), (e[:, 0], e[:, 1])), shape=(n, n)), directed=False); return l[T[:, 0]], k

def belt(V, key, P, UV, mat, loopkey=None):
    """履带：每个顶点记住沿履带环走到哪儿（s）、离环多远（loc），开起来就整圈滑着走"""
    from scipy.spatial import cKDTree; from scipy.ndimage import gaussian_filter1d
    t = V.loops()[loopkey or key]; lp = V.looppath(t)*S; lp = np.stack([-lp[:, 0], lp[:, 1]], 1)      # (前后 y, 高 z)
    cen = lp.mean(0); lp = np.vstack([lp, lp[:1]]); s0 = np.r_[0, np.cumsum(np.linalg.norm(np.diff(lp, axis=0), axis=1))]; u = np.linspace(0, s0[-1], 4001); q = np.stack([np.interp(u, s0, lp[:, k]) for k in (0, 1)], 1)[:-1]; q = np.stack([gaussian_filter1d(q[:, k], 40, mode="wrap") for k in (0, 1)], 1); lo = q[np.argmin(q[:, 1])]; i = int(np.argmin(q[:, 1])); d = q[(i+20) % 4000, 0]-q[i-20, 0]
    if d > 0: q = q[::-1]                       # 底边朝后走为正
    q = np.vstack([q, q[:1]]); s1 = np.r_[0, np.cumsum(np.linalg.norm(np.diff(q, axis=0), axis=1))]; Ln = s1[-1]; u = np.linspace(0, Ln, 2001); loop = np.stack([np.interp(u, s1, q[:, k]) for k in (0, 1)], 1); tg = np.gradient(np.vstack([loop[-3:-1], loop, loop[1:3]]), axis=0)[2:-2]; ang = np.unwrap(np.arctan2(tg[:, 1], tg[:, 0])); kd = cKDTree(loop[:-1]); data = {}
    for sd, sg in (("L", -1), ("R", 1)):
        m = P[:, :, 0].mean(1)*sg > 0; o = mesh("track"+sd, P[m], UV[m], [mat], merge=0.0004); n = len(o.data.vertices); v = np.empty(n*3, np.float32); o.data.vertices.foreach_get("co", v); v = v.reshape(-1, 3); T = np.empty(len(o.data.polygons)*3, np.int32); o.data.polygons.foreach_get("vertices", T); T = T.reshape(-1, 3)
        # 一块履带板连成一片的：整片用一个 s（不变形）；连成长条的：每个点各自走
        from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
        e = np.concatenate([T[:, :2], T[:, 1:]]); k, l = connected_components(coo_matrix((np.ones(len(e), np.int8), (e[:, 0], e[:, 1])), shape=(n, n)), directed=False); c = np.stack([np.bincount(l, v[:, j], k)/np.maximum(np.bincount(l, minlength=k), 1) for j in (1, 2)], 1); ext = np.zeros(k); np.maximum.at(ext, l, np.hypot(v[:, 1]-c[l, 0], v[:, 2]-c[l, 1])); small = ext[l] < 0.22; ref = np.where(small[:, None], c[l], v[:, 1:]); _, near = kd.query(ref); dd = v[:, 1:]-loop[near]; a = ang[near]; loc = np.stack([dd[:, 0]*np.cos(a)+dd[:, 1]*np.sin(a), -dd[:, 0]*np.sin(a)+dd[:, 1]*np.cos(a)], 1)
        data.update({"x"+sd: v[:, 0], "loc"+sd: loc.astype(np.float32), "s"+sd: (near/2000*Ln).astype(np.float32), "loop"+sd: loop.astype(np.float32), "ang"+sd: ang.astype(np.float32), "len"+sd: Ln}); print("track", sd, "verts", n, "pieces", k, "small", round(float(small.mean()), 2), "loop", round(float(Ln), 2))
    np.savez(f"{OUT}/{key}_track.npz", **data)

def tracked(key, gunre=r"^(Gun\d*)$"):
    bpy.ops.wm.read_factory_settings(use_empty=True); V, info, G, P, UV, g = gather("veh", key); d = f"{TX}/veh_{key}"; M = baked(key, d); W = info.get("art_wheels") or {k: dict(c=[v["c"][str(i)] if str(i) in v["c"] else v["c"][i] for i in (1, 2, 3)], r=v["r"]) for k, v in info["wheels"].items()}; J = lambda k: (lambda a: np.array([a[i] if i in a else a[str(i)] for i in (1, 2, 3)], float))(info[k]); tur = B3(J("tur"))*S; gun = B3(J("gun"))*S if info.get("gun") else tur
    grp = {}
    for q in G:
        n = q["g"]; nm = "track" if q["trk"] else n.lower() if re.match(r"^W\d+$", n) else "gun" if re.match(gunre, n) else "turret" if re.match(r"^(Turret|Rws)", n) else "hull"
        if q["k"] == "erag": continue      # 整组爆反的另一份，和单块的是同一批面
        grp.setdefault(nm, []).append(q["id"])
    glass_ = {q["id"] for q in G if q["a"] is not None}; Gm = bpy.data.materials.new("glass"); glass(Gm); out = dict(tur=tur.tolist(), gun=gun.tolist(), wheels={})
    for nm, ids in grp.items():
        m = np.isin(g, ids)
        if nm == "track": belt(V, key, P[m], UV[m], M); continue
        c = tur if nm == "turret" else gun if nm == "gun" else B3(np.array(W[nm.upper()]["c"], float))*S if nm in {k.lower() for k in W} else np.zeros(3); mesh(nm, P[m], UV[m], [M, Gm], np.isin(g[m], list(glass_)).astype(int), c)
        if nm in {k.lower() for k in W}: out["wheels"][nm] = dict(c=c.tolist(), r=W[nm.upper()]["r"]*S)
    if "gun" not in grp: json.dump(out, open(f"{OUT}/{key}.json", "w")); save(key+"2"); return
    gm = P[np.isin(g, grp["gun"])].reshape(-1, 3); out["muz"] = [float(np.median(gm[gm[:, 1] > gm[:, 1].max()-0.05][:, 0])), float(gm[:, 1].max()), float(np.median(gm[gm[:, 1] > gm[:, 1].max()-0.05][:, 2]))]; json.dump(out, open(f"{OUT}/{key}.json", "w")); print(key, {k: v for k, v in out.items() if k != "wheels"}); save(key+"2")

def hq17():
    """红旗-17：车体、炮塔（垂直发射井 + 跟踪雷达）、顶上单独转的搜索雷达"""
    bpy.ops.wm.read_factory_settings(use_empty=True); V, info, G, P, UV, g = gather("veh", "hq17"); M = baked("hq17", f"{TX}/veh_hq17"); J = lambda k: (lambda a: np.array([a[i] if i in a else a[str(i)] for i in (1, 2, 3)], float))(info[k]); tur = B3(J("tur"))*S; W = info.get("art_wheels") or {k: dict(c=[v["c"][str(i)] if str(i) in v["c"] else v["c"][i] for i in (1, 2, 3)], r=v["r"]) for k, v in (info.get("wheels") or {}).items()}; out = dict(tur=tur.tolist(), gun=tur.tolist(), wheels={}); grp = {}; Gm = bpy.data.materials.new("glass"); glass(Gm)
    for q in G: n = q["g"]; grp.setdefault(n.lower() if re.match(r"^W\d+$", n) else "turret" if n.startswith("Turret") else "hull", []).append(q["id"])
    cl = [q["id"] for q in G if q["a"] is not None]; t = np.isin(g, grp["turret"]); zc = P[:, :, 2].mean(1); zz = P[t][:, :, 2]; hi = t & (P[:, :, 2].min(1) > float(os.environ.get("RZ", "4.35"))); rc = P[hi].reshape(-1, 3); rc = np.array([(rc[:, 0].min()+rc[:, 0].max())/2, (rc[:, 1].min()+rc[:, 1].max())/2, rc[:, 2].min()]); out["radar"] = rc.tolist(); print("雷达", hi.sum(), rc, "炮塔顶", zz.max())
    for nm, ids in grp.items():
        m = np.isin(g, ids) & (~hi if nm == "turret" else True); c = tur if nm == "turret" else np.zeros(3) if nm == "hull" else B3(np.array(W[nm.upper()]["c"], float))*S; mesh(nm, P[m], UV[m], [M, Gm], np.isin(g[m], cl).astype(int), c)
        if nm[0] == "w": out["wheels"][nm] = dict(c=c.tolist(), r=W[nm.upper()]["r"]*S)
    mesh("radar", P[hi], UV[hi], [M, Gm], None, rc); json.dump(out, open(f"{OUT}/hq17.json", "w")); save("hq172")
def pantsir():
    bpy.ops.wm.read_factory_settings(use_empty=True); V, info, G, P, UV, g = gather("veh", "pantsir"); M = baked("pantsir", f"{TX}/veh_pantsir", dust=0.35); J = lambda k: (lambda a: np.array([a[i] if i in a else a[str(i)] for i in (1, 2, 3)], float))(info[k]); tur = B3(J("tur"))*S; gun = B3(J("gun"))*S; rad_ = B3(np.array([0, 10.9, 9.31]))*S; Gm = bpy.data.materials.new("glass"); glass(Gm); out = dict(tur=tur.tolist(), gun=gun.tolist(), radar=rad_.tolist(), wheels={})
    for q in G:
        m = g == q["id"]; n = q["g"]; nm = "radar" if q["k"] == "radar" else n.lower(); nm = "hull" if nm == "body" else nm
        if q["a"] is not None: continue
        c = tur if nm == "turret" else gun if nm == "gun" else rad_ if nm == "radar" else np.zeros(3)
        if nm[0] == "w": b = P[m].reshape(-1, 3); c = (b.min(0)+b.max(0))/2; out["wheels"][nm] = dict(c=c.tolist(), r=1.876*S)
        mesh(nm, P[m], UV[m], [M], None, c)
    json.dump(out, open(f"{OUT}/pantsir.json", "w")); save("pantsir2")

def air(key, src, parts, dust=0.0):
    bpy.ops.wm.read_factory_settings(use_empty=True); V, info, G, P, UV, g = gather("air", src); M = baked(key, f"{TX}/air_{src}", dust=dust, micro=0.35, rough=0.95); Gm = bpy.data.materials.new("glass"); glass(Gm, (0.01, 0.014, 0.016)); grp = {}; clear = [q["id"] for q in G if q["a"] is not None]
    for q in G:
        if (q["g"].startswith("Gear") and key in ("gj2", "su25", "j16") and q["g"] != "GearD") or (key in ("su25", "j16") and re.match(r"^Brk|^GDoor", q["g"])): continue       # 起落架收起来
        nm = parts.get(q["g"], "body"); grp.setdefault(nm, []).append(q["id"])
    out = {}
    for nm, ids in grp.items():
        m = np.isin(g, ids); r = info.get({"prop": "prop", "rotor": "rotor", "rotor2": "rotor", "trotor": "trotor"}.get(nm, "-")); c = B3(np.array([r["p"][i] if i in r["p"] else r["p"][str(i)] for i in (1, 2, 3)], float))*S if r else np.zeros(3); out[nm] = c.tolist(); mesh(nm, P[m], UV[m], [M, Gm], np.isin(g[m], clear).astype(int), c)
    b = P.reshape(-1, 3); out["lo"] = b.min(0).tolist(); out["hi"] = b.max(0).tolist(); json.dump(out, open(f"{OUT}/{key}.json", "w")); print(key, out); save(key+"_2")

def tank99():
    """给第一部的 99A 添一个 104 号炮塔"""
    import prep
if __name__ == "__main__":
    for a in sys.argv[1:]:
        if a in ("t90m", "bmpt", "zbd04g", "t72b3", "bmp2", "brdm2"): tracked(a)
        elif a == "hq17": hq17()
        elif a == "ka52": air("ka52", "ka52", {"Rotor": "rotor", "Rotor2": "rotor2"}, 0.05)
        elif a == "su25": air("su25", "su25", {})
        elif a == "pantsir": pantsir()
        elif a == "gj2": air("gj2", "gj2", {"Prop": "prop", "PropHub": "prop"})
        elif a == "z10": air("z10", "z10", {"Rotor": "rotor", "TRotor": "trotor"}, 0.1)
