"""游戏里最新版的载具 → 影片用的装配件（每辆一个 .blend + .json + 履带数据）
python veh.py ztz99a2 m1a2dc air:ka52 …"""
import bpy, bmesh, numpy as np, os, sys, math, re, json
W = os.environ["W"]; S_ = os.environ["S"]; TX = os.environ["FILMTEX"]; KT = os.environ["KITTEX"]; OUT = S_+"/pf"; U = 1/2.8
sys.path[:0] = [W+"/tools/models", os.path.dirname(os.path.abspath(__file__))]
from mats import *
B3 = lambda P: np.stack([P[..., 0], -P[..., 2], P[..., 1]], -1)
def J(a): return np.array([a[i] if i in a else a[str(i)] for i in (1, 2, 3)], float) if isinstance(a, dict) else np.array(a, float)
def mesh(name, P, N, UV, mats, mi=None, o=(0, 0, 0)):
    """三角形 → 物体；用打包时算好的顶点法线"""
    q = np.round(np.concatenate([P.reshape(-1, 3)/1e-4, N.reshape(-1, 3)*64], 1)).astype(np.int64); _, ix, inv = np.unique(q, axis=0, return_index=True, return_inverse=True); inv = inv.reshape(-1, 3); ok = (inv[:, 0] != inv[:, 1]) & (inv[:, 1] != inv[:, 2]) & (inv[:, 0] != inv[:, 2]); T = inv[ok]; V = P.reshape(-1, 3)[ix]-np.asarray(o, float); n = len(T)
    me = bpy.data.meshes.new(name); me.vertices.add(len(V)); me.vertices.foreach_set("co", V.astype(np.float32).ravel()); me.loops.add(3*n); me.loops.foreach_set("vertex_index", T.astype(np.int32).ravel()); me.polygons.add(n); me.polygons.foreach_set("loop_start", np.arange(0, 3*n, 3, dtype=np.int32)); me.polygons.foreach_set("use_smooth", np.ones(n, bool))
    u = me.uv_layers.new(name="UVMap"); q = np.asarray(UV, float)[ok].reshape(-1, 2).copy(); q[:, 1] = 1-q[:, 1]; u.data.foreach_set("uv", q.astype(np.float32).ravel())
    for m in mats: me.materials.append(m)
    if mi is not None: me.polygons.foreach_set("material_index", np.asarray(mi)[ok].astype(np.int32))
    me.update(calc_edges=True); me.normals_split_custom_set(N[ok].reshape(-1, 3).astype(np.float32).tolist()); ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob); ob.location = o; return ob
def flat(name, rgb, a=None):
    m = bpy.data.materials.new(name); T, b, out = fresh(m); c = (np.asarray(rgb, float)/255); c = np.where(c <= .04045, c/12.92, ((c+.055)/1.055)**2.4); b.inputs["Base Color"].default_value = (*c, 1); b.inputs["Roughness"].default_value = 0.55; b.inputs["Specular IOR Level"].default_value = 0.3; return m
def tracks(key, P, N, UV, mat, W_):
    """履带：每个顶点记住沿履带环走到哪儿、离环多远"""
    import vehart as V; from scipy.spatial import cKDTree; from scipy.ndimage import gaussian_filter1d; from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
    t = V.loops().get(key)
    if t is None: return None
    lp = V.looppath(t)*U; lp = np.stack([-lp[:, 0], lp[:, 1]], 1); lp = np.vstack([lp, lp[:1]]); s0 = np.r_[0, np.cumsum(np.linalg.norm(np.diff(lp, axis=0), axis=1))]; u = np.linspace(0, s0[-1], 4001); q = np.stack([np.interp(u, s0, lp[:, k]) for k in (0, 1)], 1)[:-1]; q = np.stack([gaussian_filter1d(q[:, k], 40, mode="wrap") for k in (0, 1)], 1); i = int(np.argmin(q[:, 1])); d = q[(i+20) % 4000, 0]-q[i-20, 0]
    if d > 0: q = q[::-1]
    q = np.vstack([q, q[:1]]); s1 = np.r_[0, np.cumsum(np.linalg.norm(np.diff(q, axis=0), axis=1))]; Ln = s1[-1]; u = np.linspace(0, Ln, 2001); loop = np.stack([np.interp(u, s1, q[:, k]) for k in (0, 1)], 1); tg = np.gradient(np.vstack([loop[-3:-1], loop, loop[1:3]]), axis=0)[2:-2]; ang = np.unwrap(np.arctan2(tg[:, 1], tg[:, 0])); kd = cKDTree(loop[:-1]); data = {}
    for sd, sg in (("L", -1), ("R", 1)):
        m = P[:, :, 0].mean(1)*sg > 0; o = mesh("track"+sd, P[m], N[m], UV[m], [mat]); me = o.data; n = len(me.vertices); v = np.empty(n*3, np.float32); me.vertices.foreach_get("co", v); v = v.reshape(-1, 3); T = np.empty(len(me.polygons)*3, np.int32); me.polygons.foreach_get("vertices", T); T = T.reshape(-1, 3)
        _, w = np.unique(np.round(v/2e-4).astype(np.int64), axis=0, return_inverse=True); w = w.reshape(-1); e = np.concatenate([w[T[:, :2]], w[T[:, 1:]]]); nw = w.max()+1; k, l = connected_components(coo_matrix((np.ones(len(e), np.int8), (e[:, 0], e[:, 1])), shape=(nw, nw)), directed=False); l = l[w]; c = np.stack([np.bincount(l, v[:, j], k)/np.maximum(np.bincount(l, minlength=k), 1) for j in (1, 2)], 1); ext = np.zeros(k); np.maximum.at(ext, l, np.hypot(v[:, 1]-c[l, 0], v[:, 2]-c[l, 1])); small = ext[l] < 0.22; ref = np.where(small[:, None], c[l], v[:, 1:]); _, near = kd.query(ref); dd = v[:, 1:]-loop[near]; a = ang[near]; loc = np.stack([dd[:, 0]*np.cos(a)+dd[:, 1]*np.sin(a), -dd[:, 0]*np.sin(a)+dd[:, 1]*np.cos(a)], 1)
        data.update({"x"+sd: v[:, 0], "loc"+sd: loc.astype(np.float32), "s"+sd: (near/2000*Ln).astype(np.float32), "loop"+sd: loop.astype(np.float32), "ang"+sd: ang.astype(np.float32), "len"+sd: Ln}); print("  履带", sd, n, "块", k, "整块的", round(float(small.mean()), 2))
    np.savez(f"{OUT}/{key}_track.npz", **data); return True
def ground(key):
    bpy.ops.wm.read_factory_settings(use_empty=True); import vehdet as vd
    c = vd.load(key, True, lambda *a: None); info = c.info; ok = (c.k != "era") if (c.k == "erag").any() else np.ones(len(c.P), bool)
    from vehshot import single
    ok &= single(c, vd.e); M = hero(key, f"{TX}/veh_{key}"); Gl = bpy.data.materials.new("glass"); glass(Gl); mats = [M, Gl]; fk = {}
    for i in np.where(ok & c.flat)[0]:
        t = tuple(c.gc[i].astype(int))
        if t not in fk: fk[t] = len(mats); mats.append(flat("flat%d" % len(mats), t))
    mi = np.zeros(len(c.P), int)
    for i in np.where(ok & c.flat)[0]: mi[i] = fk[tuple(c.gc[i].astype(int))]
    mi[c.k == "glass"] = 1; WH = info.get("art_wheels") or info.get("wheels") or {}; WH = {k: dict(c=B3(J(v["c"]))*U, r=v["r"]*U) for k, v in WH.items()}; tur = B3(J(info["tur"]))*U if info.get("tur") else np.zeros(3); gun = B3(J(info["gun"]))*U if info.get("gun") else tur
    def nm(g): return "track" if g == "Trk" else g if g in WH else "gun" if re.match(r"^Gun\d*$", g) else "turret" if re.match(r"^(Turret|Rws|Las|Gun|Cmd|Radar|Hatch)", g) else "hull"
    ng = np.array([nm(g) for g in c.g]); out = dict(tur=tur.tolist(), gun=gun.tolist(), wheels={}, kind="veh", groups=sorted(set(c.g.tolist())))
    det = None
    if c.items or c.lines: P, N, T, Mk, C, G = c.tri(); det = (B3(P), B3(N), T, Mk, C, np.array([nm(g) for g in G])); l, pal = vd_pal(C[Mk]); kid = np.zeros(len(P), int); kid[Mk] = l+1; km = [kitmat("kit", KT)]+[kitmat(f"kit{i}", KT, np.clip(t/.70, 0, 1.4)) for i, t in enumerate(pal)]
    for n in sorted(set(ng[ok].tolist()) | (set(det[5].tolist()) if det else set())):
        q = ok & (ng == n); P, N, UV = B3(c.P[q]), B3(c.N[q]), c.UV[q]
        if n == "track":
            if not tracks(key, P, N, UV, M, WH): mesh("track", P, N, UV, [M])
            continue
        o = tur if n == "turret" else gun if n == "gun" else WH[n]["c"] if n in WH else np.zeros(3); mesh(n, P, N, UV, mats, mi[q], o)
        if n in WH: out["wheels"][n] = dict(c=WH[n]["c"].tolist(), r=WH[n]["r"])
        if det is not None and (det[5] == n).any(): d = det[5] == n; mesh(n+"_det", det[0][d], det[1][d], det[2][d], km, kid[d], o)
        if n == "gun": g3 = P.reshape(-1, 3); y = g3[:, 1].max(); e_ = g3[g3[:, 1] > y-0.05]; out["muz"] = [float(np.median(e_[:, 0])), float(y), float(np.median(e_[:, 2]))]
    P = B3(c.P[ok]).reshape(-1, 3); out["lo"], out["hi"] = P.min(0).tolist(), P.max(0).tolist(); json.dump(out, open(f"{OUT}/{key}.json", "w")); save(key); print(key, {k: v for k, v in out.items() if k not in ("wheels",)}, len(out["wheels"]), "轮", flush=True)
def vd_pal(C): from vehshot import palette; return palette(C)
def save(k): obs = set(bpy.data.objects); bpy.data.libraries.write(f"{OUT}/{k}.blend", obs, fake_user=True, compress=False)
def air(key):
    bpy.ops.wm.read_factory_settings(use_empty=True); import vehart as V; V.SRC = TX; info, G, P, N, UV, g, n, A = V.gather("air", key, print); M = hero("air_"+key, f"{TX}/air_{key}", air=True); Gl = bpy.data.materials.new("glass"); glass(Gl, (0.01, 0.014, 0.016)); P, N = B3(P)*U, B3(N); out = dict(kind="air", parts={}); grp = {}; clear = [q["id"] for q in G if q["a"] is not None]
    for q in G:
        k = q["g"]
        if re.match(r"^(Gear|GDoorO|Brk)", k): continue
        grp.setdefault({"Rotor": "rotor", "Rotor2": "rotor2", "TRotor": "trotor", "Prop": "prop", "PropHub": "prop"}.get(k, "body"), []).append(q["id"])
    for nm, ids in grp.items():
        m = np.isin(g, ids); r = info.get({"rotor2": "rotor2"}.get(nm, nm)) or (info.get("rotor") if nm == "rotor2" else None); o = B3(J(r["p"]))*U if isinstance(r, dict) and r.get("p") else np.zeros(3); out["parts"][nm] = o.tolist(); mesh(nm, P[m], N[m], UV[m], [M, Gl], np.isin(g[m], clear).astype(int), o)
    b = P.reshape(-1, 3); out["lo"], out["hi"] = b.min(0).tolist(), b.max(0).tolist(); out["groups"] = sorted({q["g"] for q in G}); json.dump(out, open(f"{OUT}/air_{key}.json", "w")); save("air_"+key); print(key, out, flush=True)
if __name__ == "__main__":
    for a in sys.argv[1:]: (air(a[4:]) if a.startswith("air:") else ground(a))
