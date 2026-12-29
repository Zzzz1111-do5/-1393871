"""第二部片子的搭景和渲染：地形网格、地面材质、车辆绑定、锁定机位的「底板 + 小块」渲染。时间表在 battle.py，镜头在 shots2.py。
FILM=<工作目录> python stage.py s05 --w 1920 --spp 10            正片
FILM=<工作目录> python stage.py s05 --w 480 --spp 2 --step 24     小样"""
import bpy, numpy as np, math, os, sys, time, json
from mathutils import Matrix, Vector
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lib, nodes, battle as B
from lib import T3, Rx, Ry, Rz, look, append, props, scatter, MIST
from nodes import NT, fresh, cheap, SHEEN
from world import *
F = os.environ["FILM"]; FPS = 24.0; TEX = F+"/assets/ph/tex"; PF = F+"/assets/prefab"; HIDE = T3(0, 0, -900)
SKYH = "kloppenheim_06_puresky_8k"
mt = lambda M: Matrix(np.asarray(M, float).tolist())

# ================================================================ 地面材质
def ground(trails=0, rip=1.0, name="sand"):
    """颜色来自 0.9 米一格的地表图；近处叠扫描图的明暗和法线：沙丘用风成沙纹，盐湖用干裂地 + 碎石，石山用砂岩（三向投影）"""
    mat = bpy.data.materials.new(name); T, b, out = fresh(mat); geo = T.n("ShaderNodeNewGeometry"); W = geo.outputs["Position"]; Ng = geo.outputs["Normal"]; cd = T.n("ShaderNodeCameraData").outputs["View Distance"]; near = T.ss(cd, 170, 10); mid = T.ss(cd, 1100, 50)
    def pk(n): im = bpy.data.images.load(f"{F}/assets/tread/{n}.png", check_existing=True); im.colorspace_settings.name = "Non-Color"; return im
    def mp(v, sc, rot=0.0, loc=(0, 0, 0)):
        nd = T.n("ShaderNodeMapping"); T.L(v, nd.inputs["Vector"]); nd.inputs["Scale"].default_value = (sc, sc, sc); nd.inputs["Rotation"].default_value = (0, 0, rot); nd.inputs["Location"].default_value = loc; return nd.outputs[0]
    vA = T.sep(T.attr("nz").outputs["Vector"]); big, med, fin = vA[0], vA[1], vA[2]; wa = T.attr("wp").outputs["Vector"]; wp = T.vm("ADD", W, wa); mk = T.sep(T.attr("msk").outputs["Vector"]); sand, rock, wash = mk[0], mk[1], mk[2]; hard = T.m("SUBTRACT", 1.0, T.m("MINIMUM", T.add(sand, rock), 1.0))
    L = 7200.0; mc = T.img(pk("w2_col"), mp(W, 1/L, 0, (3600/L, 1600/L, 0)), ext="MIRROR").outputs["Color"]; base = T.mix(1.0, mc, mc, "MULTIPLY"); col = base
    A = T.sep(T.img(pk("beach"), mp(wp, 1/5.6, 1.5708)).outputs["Color"]); G = T.sep(T.img(pk("gravel"), mp(W, 1/1.9, 0.7)).outputs["Color"]); D = T.sep(T.img(pk("dryrock"), mp(wp, 1/4.0, 0.35)).outputs["Color"]); D2 = T.sep(T.img(pk("dryrock"), mp(W, 1/13.7, 1.9)).outputs["Color"]); M = T.sep(T.img(pk("mud"), mp(wp, 1/2.6, 1.1)).outputs["Color"])
    ri = T.n("ShaderNodeTexImage", interpolation="Linear", extension="REPEAT"); ri.image = pk("sandst"); ri.projection = "BOX"; ri.projection_blend = 0.3; T.L(mp(W, 1/9.0), ri.inputs[0]); R = T.sep(ri.outputs["Color"])
    lum = lambda c: T.mul(c[2], 3.0); fade = lambda k, w: T.m("MULTIPLY_ADD", T.add(k, -1.0), w, 1.0)      # 平均亮度是 1
    ks = T.mul(T.m("MULTIPLY_ADD", A[2], 0.5, 0.65), 1.0); pan = T.ss(med, 0.42, 0.62); kl = T.mul(fade(lum(D), T.mul(T.ss(cd, 420, 30), T.m("SUBTRACT", 1.0, T.mul(pan, 0.75)))), T.mul(fade(lum(M), T.mul(pan, T.ss(cd, 300, 20))), fade(lum(D2), T.mul(T.ss(cd, 1500, 200), 0.55)))); kr = T.mul(fade(lum(R), 0.85), fade(lum(D2), 0.5)); k = T.add(T.add(T.mul(ks, sand), T.mul(kl, hard)), T.mul(kr, rock)); k = T.mul(k, T.m("MULTIPLY_ADD", T.add(lum(G), -1.0), T.mul(near, 0.30), 1.0)); col = T.vm("SCALE", col, scale=T.mul(k, T.m("MULTIPLY_ADD", med, 0.16, 0.92)))
    ripk = T.mul(T.mul(T.sep(wa)[2], rip), sand); trn = None
    if trails:      # 车辙，做法同 nodes.sand
        a = T.sep(T.attr("trm").outputs["Vector"]); dv = T.sep(T.attr("trd").outputs["Vector"]); val = None; lo = None
        for i in range(trails):
            v = T.n("ShaderNodeValue", name=f"TRAIL{i}"); v.outputs[0].default_value = -1e6; q = T.n("ShaderNodeValue", name=f"TRAIL0_{i}"); q.outputs[0].default_value = -1e6; c_ = T.m("COMPARE", a[2], float(i), 0.5); val = T.mul(c_, v.outputs[0]) if val is None else T.m("MULTIPLY_ADD", c_, v.outputs[0], val); lo = T.mul(c_, q.outputs[0]) if lo is None else T.m("MULTIPLY_ADD", c_, q.outputs[0], lo)
        im = pk("tread"); px = T.n("ShaderNodeValue", name="PXM"); px.outputs[0].default_value = 0.0005; on = T.mul(T.ss(T.m("SUBTRACT", val, a[0]), 0.0, 0.25), T.ss(T.m("SUBTRACT", a[0], lo), 0.0, 3.0)); w = T.add(T.mul(T.m("ABSOLUTE", a[1]), 1/1.5), 0.5-1.39/1.5); q = T.sep(T.img(im, T.comb(T.mul(a[0], 1/9.984), T.m("MINIMUM", T.m("MAXIMUM", w, 0.003), 0.997), 0)).outputs["Color"])
        dark = T.m("MULTIPLY_ADD", q[2], -2.0, 1.0, clamp=True); lite = T.m("MULTIPLY_ADD", q[2], 2.0, -1.0, clamp=True); soft = T.m("MULTIPLY_ADD", sand, 0.55, 0.45); st = T.mul(T.mul(on, 0.9), soft); gu = T.mul(T.m("MULTIPLY_ADD", q[0], 3.0, -1.5), T.ss(T.mul(cd, px.outputs[0]), 0.085, 0.025)); gw = T.mul(T.m("MULTIPLY_ADD", q[1], 3.0, -1.5), T.m("SIGN", a[1]))
        trn = T.vm("SCALE", T.comb(T.mul(T.m("MULTIPLY_ADD", gu, dv[1], T.mul(gw, dv[0])), -1.0), T.m("MULTIPLY_ADD", gu, dv[0], T.mul(T.mul(gw, dv[1]), -1.0)), 0), scale=st); col = T.mix(T.mul(T.mul(dark, 0.34), T.mul(on, soft)), col, T.vm("SCALE", base, scale=0.50)); col = T.mix(T.mul(T.mul(lite, 0.27), T.mul(on, soft)), col, T.vm("SCALE", base, scale=1.22)); ripk = T.mul(ripk, T.m("MULTIPLY_ADD", T.mul(T.ss(dark, 0.05, 0.35), on), -0.9, 1.0))
    ns = T.mul(T.mul(mid, 1.8), T.mul(T.ss(med, 0.3, 0.62, 0.35, 1.0), ripk)); ng = T.mul(near, T.m("MULTIPLY_ADD", rock, -0.6, 1.0)); nd_ = T.mul(T.mul(T.ss(cd, 500, 20), hard), T.m("MULTIPLY_ADD", pan, -0.8, 1.7)); nm = T.mul(T.mul(T.ss(cd, 300, 15), hard), T.mul(pan, 1.3)); n2 = T.mul(T.mul(T.ss(cd, 1800, 150), T.m("SUBTRACT", 1.0, sand)), 0.9)
    def rot(c, r, k):       # 贴图转了角度，法线的 xy 也要转回来
        x = T.add(c[0], -0.5); y = T.add(c[1], -0.5); cs, sn = math.cos(r), math.sin(r); return T.mul(T.add(T.mul(x, cs), T.mul(y, sn)), k), T.mul(T.add(T.mul(y, cs), T.mul(x, -sn)), k)
    parts = [(T.mul(T.add(A[1], -0.5), ns), T.mul(T.m("SUBTRACT", 0.5, A[0]), ns)), rot(G, 0.7, ng), rot(D, 0.35, nd_), rot(M, 1.1, nm), rot(D2, 1.9, n2)]; X = Y = None
    for x, y in parts: X = x if X is None else T.add(X, x); Y = y if Y is None else T.add(Y, y)
    N = T.vm("ADD", Ng, T.comb(X, Y, 0)); rb = T.n("ShaderNodeBump"); rb.inputs["Strength"].default_value = 0.8; rb.inputs["Distance"].default_value = 0.55; T.L(T.mul(R[2], rock), rb.inputs["Height"]); N = T.vm("ADD", N, T.vm("SCALE", T.vm("SUBTRACT", rb.outputs[0], Ng), scale=T.mul(rock, 1.0)))
    if trn is not None: N = T.vm("ADD", N, trn)
    col = T.mix(T.mul(T.ss(T.vm("DOT_PRODUCT", geo.outputs["Incoming"], Ng), 0.75, 0.0, 0.0, SHEEN), T.m("SUBTRACT", 1.0, rock)), col, (1, 1, 1), "ADD"); T.L(col, b.inputs["Base Color"]); b.inputs["Roughness"].default_value = 0.93; b.inputs["Specular IOR Level"].default_value = 0.20; T.L(T.vm("NORMALIZE", N), b.inputs["Normal"]); cheap(T, b, out, T.vm("SCALE", base, scale=0.97)); return mat

# ================================================================ 地形网格
def terrain(hf, center, az, fov, mat, near=1.0, far=7000.0, nr=900, na=1500, paths=(), rip_geo=0.0, back=True, dense=None):
    """以 center 为圆心的极坐标网格；视野外粗一圈（影子、反弹光）"""
    P_ = list(paths); from lib import fbm as fb
    def build(a0, a1, na, r, nm, det):
        A = np.linspace(a0, a1, na); R = np.asarray(r); X = center[0]+R[:, None]*np.cos(A)[None]; Y = center[1]+R[:, None]*np.sin(A)[None]; Z = hf(X, Y); fr = np.ones_like(Z); s, rk, wk = [q.reshape(Z.shape) for q in hf.mask(X, Y)]; Z = Z-(np.maximum(0, R-300)**2/(2*6.4e6))[:, None]
        if det and rip_geo > 0:
            import cv2; from scipy.ndimage import map_coordinates; w = 1-ss(R, 8, 26)[:, None]
            d = cv2.imread(f"{TEX}/aerial_beach_01/aerial_beach_01_Displacement_4k.png", cv2.IMREAD_UNCHANGED); d = (d if d.ndim == 2 else d[..., 0]).astype(np.float32); d = cv2.GaussianBlur((d-d.min())/(d.max()-d.min()), (0, 0), 2); N = d.shape[0]; u = -Y/5.6; v = X/5.6; Z = Z+(map_coordinates(d, [((1-(v % 1))*N) % N, (u % 1)*N], order=1, mode="grid-wrap")-0.5)*0.05*rip_geo*w*s; fr = 1-0.7*np.broadcast_to(w, Z.shape)
        nR, nA = Z.shape; co = np.stack([X, Y, Z], -1).astype(np.float32).reshape(-1, 3); i = (np.arange(nR-1)[:, None]*nA+np.arange(nA-1)[None]).ravel(); q = np.stack([i, i+nA, i+nA+1, i+1], 1).astype(np.int32); me = bpy.data.meshes.new(nm); me.vertices.add(len(co)); me.vertices.foreach_set("co", co.ravel()); me.loops.add(q.size); me.loops.foreach_set("vertex_index", q.ravel()); me.polygons.add(len(q)); me.polygons.foreach_set("loop_start", np.arange(0, q.size, 4, dtype=np.int32)); me.polygons.foreach_set("use_smooth", np.ones(len(q), bool)); me.update(calc_edges=True); c = co.astype(np.float64)
        def att(k, v): a = me.attributes.new(k, "FLOAT_VECTOR", "POINT"); a.data.foreach_set("vector", np.asarray(v, np.float32).ravel())
        att("nz", np.stack([fb(c[:, 0], c[:, 1], 0.021, 4, 3), fb(c[:, 0], c[:, 1], 0.33, 4, 5), fb(c[:, 0], c[:, 1], 2.6, 3, 7)], 1)); att("wp", np.stack([fb(c[:, 0], c[:, 1], 0.045, 2, 11)-0.5, fb(c[:, 0], c[:, 1], 0.045, 2, 13)-0.5, fr.ravel()/5.0], 1)*5.0); att("msk", np.stack([s.ravel(), rk.ravel(), wk.ravel()], 1))
        if P_:
            n_ = len(co); tm = np.zeros((n_, 3)); tm[:, 1] = 50; tm[:, 2] = -1; td = np.zeros((n_, 3))
            for k, p in enumerate(P_): u, v, d = p.project(c[:, 0], c[:, 1], 4.0); ok = np.isfinite(d) & (np.abs(v) < np.abs(tm[:, 1])); an = p.a[np.clip((u/p.st).astype(int), 0, len(p.a)-1)]; tm[ok] = np.stack([u, v, np.full(n_, k)], 1)[ok]; td[ok] = np.stack([-np.sin(an), np.cos(an), 0*an], 1)[ok]
            att("trm", tm); att("trd", td)
        o = bpy.data.objects.new(nm, me); bpy.context.scene.collection.objects.link(o); me.materials.append(mat)
        if me.polygons[len(me.polygons)//2].normal.z < 0: me.flip_normals()
        return o
    r = np.concatenate([[0.01], near*np.exp(np.linspace(0, math.log(far/near), nr))])
    if dense: r = np.unique(np.concatenate([r, np.linspace(*dense)]))      # 长焦：目标那一带多切几圈
    a = build(az-fov/2, az+fov/2, na, r, "ground", True)
    if back: build(az+fov/2, az-fov/2+2*math.pi, 420, np.concatenate([[0.01], near*np.exp(np.linspace(0, math.log(far/near), 260))]), "ground_back", False)
    return a

# ================================================================ 车辆
def renumber(o, a, b):
    """车号换一个：炮塔材质里那张字贴图"""
    p = f"{PF}/num{b}.png"
    if not os.path.exists(p):
        from PIL import Image, ImageDraw, ImageFont; f = next(ImageFont.truetype(q, 330) for q in ("/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf") if os.path.exists(q)); im = Image.new("RGBA", (768, 384), (255, 255, 255, 0)); bb = ImageDraw.Draw(im).textbbox((0, 0), b, font=f); t = Image.new("RGBA", (bb[2]-bb[0], bb[3]-bb[1]), (255, 255, 255, 0)); ImageDraw.Draw(t).text((-bb[0], -bb[1]), b, font=f, fill=(255, 255, 255, 255)); im.paste(t.resize((680, 330)), (44, 27)); im.save(p)
    for i, m in enumerate(o.data.materials):
        if m is None or not m.node_tree or not any(n.type == "TEX_IMAGE" and n.image and "num"+a in (n.image.name+n.image.filepath) for n in m.node_tree.nodes): continue
        m = m.copy(); o.data.materials[i] = m
        for n in m.node_tree.nodes:
            if n.type == "TEX_IMAGE" and n.image and "num"+a in (n.image.name+n.image.filepath): n.image = bpy.data.images.load(p, check_existing=True)
_js = {}
def info(k):
    if k not in _js: _js[k] = json.load(open(f"{PF}/{k}.json"))
    return _js[k]
def stray(d):
    """99A 的履带网格里混进了一块不是履带的零件，跟着履带转就成了飘在车头前面的一节：离履带中线远得不像话的整块收成一个点"""
    q = np.round(d["s"], 4); bad = np.isin(q, np.unique(q[np.hypot(*d["loc"].T) > 0.24]))
    if bad.any(): d["loc"] = d["loc"].copy(); d["x"] = d["x"].copy(); d["loc"][bad] = 0; d["x"][bad] = d["x"][bad].mean()
class Rig:
    """一辆车在 Blender 里的样子；near：离镜头近，履带一节一节走、天线会晃"""
    TRK = {}
    def __init__(s, u, near=True, char=False, cits=None):
        s.u = u; s.near = near; s.tos = None; k = u.kind; p = append("99a" if k == "99a" else k+"2"); s.o = {}; s.tr = {}
        for n, o in p.items():
            if n.startswith("turret") and k == "99a":
                own = u.num in ("101", "102", "103")
                if n != ("turret"+u.num if own else "turret101"): bpy.data.objects.remove(o); continue
                n = "turret"
                if not own: o.data = o.data.copy(); renumber(o, "101", u.num)
            s.o[n] = o; o.color = (*u.tint[:3], u.tint[3])
        s.cits = None
        if k == "99a" and cits:      # 车长周视镜从炮塔上拆下来，单独转
            import bmesh; o = s.o["turret"]; o.data = o.data.copy(); q = o.copy(); q.data = o.data.copy(); bpy.context.scene.collection.objects.link(q)
            for ob, keep in ((o, False), (q, True)):
                bm = bmesh.new(); bm.from_mesh(ob.data); f = [f for f in bm.faces if all(-0.78 < v.co.x < -0.12 and -1.10 < v.co.y < -0.58 and v.co.z > 0.90 for v in f.verts) != keep]; bmesh.ops.delete(bm, geom=f, context="FACES"); bm.to_mesh(ob.data); bm.free()
            s.o["cits"] = q; s.cits = cits
        if k == "99a": s.w = {n: (np.array(o.location), o.get("r", 0.36)) for n, o in s.o.items() if n[0] == "w" and n[1:].isdigit()}; s.ant = {n: np.array(s.o[n].location) for n in ("antL", "antR")}
        else: j = info(k); s.w = {n: (np.array(q["c"]), q["r"]) for n, q in j["wheels"].items()}; s.ant = {}
        if "trackL" in s.o and near:
            f = PF+f"/{k}_track.npz"; z = Rig.TRK.setdefault(k, np.load(f))
            for sd in ("L", "R"): o = s.o["track"+sd]; o.data = o.data.copy(); s.tr[sd] = {q: z[q+sd] for q in ("x", "loc", "s", "loop", "ang", "len")}; o.shape_key_add(name="a"); o.shape_key_add(name="b"); stray(s.tr[sd])
    def pose(s, T):
        u = s.u; P = u.pose(T); M = P["hull"]; r = {k: P[k] for k in ("hull", "turret", "gun") if k in s.o}; od = u.odo(T); f = min(1, abs(u.v(T))/8)
        for k, (c, rr) in s.w.items(): r[k] = M@B.tr(*c)@B.rx(-od/rr)
        for i, (k, c) in enumerate(s.ant.items()): t = T % 1000; r[k] = P["turret"]@B.tr(*c)@B.rx(rad(-3-7*f+(1.0+4*f)*B.wob(t, u.seed+9+i, 2.3)))@B.ry(rad((0.8+3*f)*B.wob(t, u.seed+19+i, 2.0)))@np.diag([1.7, 1.7, 1, 1.0])
        for k in ("trackL", "trackR"):
            if k in s.o: r[k] = M
        if s.cits: r["cits"] = P["turret"]@B.tr(-0.44, -0.85, 0)@B.rz(s.cits(T))@B.tr(0.44, 0.85, 0)
        if "radar" in s.o: j = info(u.kind); r["radar"] = P["turret"]@B.tr(*(np.array(j["radar"])-np.array(j["tur"])))@B.rz(B.radar(u, T))
        if u.dead and u.dead[1] == "cook" and T > u.dead[0]: Tt = toss(u, T); r["gun"] = Tt@np.linalg.inv(P["turret"])@P["gun"]; r["turret"] = Tt
        return r
    def deform(s, t0, t1):
        for sd, d in s.tr.items():
            kb = s.o["track"+sd].data.shape_keys.key_blocks; L = float(d["len"])
            for nm, t in (("a", t0), ("b", t1)): q = (d["s"]+s.u.odo(t)) % L; i = q/L*2000; k = np.minimum(i.astype(int), 1999); f = (i-k)[:, None]; p = d["loop"][k]*(1-f)+d["loop"][k+1]*f; a = d["ang"][k]*(1-f[:, 0])+d["ang"][k+1]*f[:, 0]; c, sn = np.cos(a), np.sin(a); l = d["loc"]; kb[nm].data.foreach_set("co", np.stack([d["x"], p[:, 0]+l[:, 0]*c-l[:, 1]*sn, p[:, 1]+l[:, 0]*sn+l[:, 1]*c], 1).astype(np.float32).ravel())
            s.o["track"+sd].data.update()
    def look(s, T):
        """烧过以后发黑"""
        u = s.u
        if not u.dead or T < u.dead[0]: return
        k = min(1.0, (T-u.dead[0])/{"cook": 2.5, "blast": 1.1}.get(u.dead[1], 9.0)); c = [a*(1-k)+b*k for a, b in zip(u.tint[:3], (0.16, 0.13, 0.115))]
        for o in s.o.values(): o.color = (*c, u.tint[3]*(1-k))
toss = B.toss      # 炮塔掀飞

class Air:
    SPIN = None      # 出单张大图用：(快门中间那一刻, 桨转快几倍)。快门收短，机身就利落；桨转快同样的倍数，虚影还是那么宽
    """飞机：fn(T)→机体矩阵；rot={部件: (轴, 每秒弧度)}"""
    def __init__(s, key, fn, rot, tint=(1, 1, 1, 0.0)):
        s.o = append(key+"_2"); s.fn = fn; s.j = info(key); s.rot = rot; s.near = True; s.u = None
        for o in s.o.values(): o.color = tint
        s.own = {}; s.box = {}
    def sever(s, cuts, parts):
        """中弹断开：cuts {块名: (面上一点, 面的朝外方向)} 把机体网格沿锯齿断口切成两截；parts {部件: (轨迹, 断开时刻)}"""
        import bmesh
        for name, (co, no) in cuts.items():
            o = s.o["body"]; o.data = o.data.copy(); pc = o.copy(); pc.data = o.data.copy(); bpy.context.scene.collection.objects.link(pc); n = Vector(no).normalized()
            for ob, keep in ((o, False), (pc, True)):
                bm = bmesh.new(); bm.from_mesh(ob.data); r = bmesh.ops.bisect_plane(bm, geom=bm.verts[:]+bm.edges[:]+bm.faces[:], dist=1e-4, plane_co=co, plane_no=n, clear_outer=not keep, clear_inner=keep)
                for v in r["geom_cut"]:
                    if isinstance(v, bmesh.types.BMVert): v.co += n*0.16*(math.sin(v.co.x*13.1+v.co.z*9.7+v.co.y*11.3)+0.7*math.sin(v.co.x*31.0-v.co.z*27.0+v.co.y*23.0))
                bm.to_mesh(ob.data); bm.free()
            s.o[name] = pc; c = np.array([tuple(v) for v in pc.bound_box]); s.box[name] = (c.min(0), c.max(0))
        for k in parts:
            if k not in s.box: c = np.array([tuple(v) for v in s.o[k].bound_box]); m = np.abs(c).max(0); m[:2] = m[:2].max(); s.box[k] = (-m, m)
        s.own = parts; return s
    def pose(s, T):
        M = s.fn(T); r = {"body": M}
        for k, (ax, w) in s.rot.items(): r[k] = M@B.tr(*s.j[k])@{"x": B.rx, "y": B.ry, "z": B.rz}[ax]((w*(T if Air.SPIN is None else Air.SPIN[0]+(T-Air.SPIN[0])*Air.SPIN[1])) % (2*math.pi))
        for k, (fn, T0) in s.own.items(): r[k] = fn(T) if T > T0 else r.get(k, M)
        return {k: v for k, v in r.items() if k in s.o}
    def deform(s, a, b): pass
    def look(s, T): pass
def gj2(fn): return Air("gj2", fn, {"prop": ("y", 2*math.pi*21)})
def ka52(fn): return Air("ka52", fn, {"rotor": ("z", 2*math.pi*5.1), "rotor2": ("z", -2*math.pi*5.1)}, tint=(0.62, 0.66, 0.62, 0.0))
def ka1(): u = B.UN["KA1"]; return ka52(u.pose).sever({"tail": ((0, -3.7, 0), (0, -1, 0))}, u.parts())
def gj1(): u = B.UN["DRONE"]; return gj2(u.pose).sever({"wing": ((-2.4, 0, 0), (-1, 0, 0))}, u.parts())
def z10(fn): return Air("z10", fn, {"rotor": ("z", 2*math.pi*5.4), "trotor": ("x", 2*math.pi*25)})

# ================================================================ 地面零碎
_pr = {}
def mute(obs, keep=0.16, k=1.25, tone=(1.0, 0.85, 0.68)):
    """扫描来的石头发粉发红：只留明暗，颜色换成这里的沙石色"""
    for m in {m for o in obs for m in o.data.materials if m and m.node_tree}:
        b = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if b is None or not b.inputs["Base Color"].links: continue
        nt = m.node_tree; src = b.inputs["Base Color"].links[0].from_socket; bw = nt.nodes.new("ShaderNodeRGBToBW"); nt.links.new(src, bw.inputs[0]); cb = nt.nodes.new("ShaderNodeCombineColor"); mx = nt.nodes.new("ShaderNodeMix"); mx.data_type = "RGBA"; mx.inputs[0].default_value = keep
        for i, t in enumerate(tone): q = nt.nodes.new("ShaderNodeMath"); q.operation = "MULTIPLY"; q.inputs[1].default_value = t*k; nt.links.new(bw.outputs[0], q.inputs[0]); nt.links.new(q.outputs[0], cb.inputs[i])
        nt.links.new(cb.outputs[0], mx.inputs[6]); nt.links.new(src, mx.inputs[7]); nt.links.new(mx.outputs[2], b.inputs["Base Color"])
def prop(n, lod):
    if n not in _pr:
        _pr[n] = props(n)
        if "namaqualand" in n: mute(_pr[n])
    return [o for o in _pr[n] if o.name.split(".")[0].endswith(lod)] or _pr[n]
def litter(c, az, spread, r0, r1, n, seed=0, bush=0.12, smin=0.5, smax=1.4, avoid=(), clear=3.2, big=0.04, br0=11.0):
    """镜头前面撒石子、石块、灌木，躲开车走的路"""
    ld = B.land(); R = np.random.RandomState(seed); st = prop("namaqualand_stones_01", "LOD2")+prop("namaqualand_rocks_01", "LOD3"); bo = prop("namaqualand_boulders_01", "LOD2")+prop("namaqualand_boulder_04", "LOD3"); bu = prop("wild_rooibos_bush", "LOD1")+prop("shrub_04", "LOD1"); k = 0; pts = {0: [], 1: [], 2: []}
    a = az+R.uniform(-spread, spread, n); r = r0*(r1/r0)**R.rand(n); x = c[0]+r*np.cos(a); y = c[1]+r*np.sin(a); ok = np.ones(n, bool)
    for p in avoid: ok &= ~np.isfinite(p.project(x, y, clear)[2])
    s, rk, wk = ld.mask(x, y); z = ld(x, y); t = R.rand(n); g = fbm(x, y, 1/9, 2, 151)
    for i in np.flatnonzero(ok):
        dn = 0.35+0.65*(1-s[i]);
        if R.rand() > dn*(0.35+1.1*g[i]): continue
        k = 1 if t[i] < bush else 2 if t[i] < bush+big and r[i] > 9 else 0
        if k == 1 and r[i] < br0: continue
        ob = (st, bu, bo)[k]; o = ob[R.randint(len(ob))].copy(); q = R.lognormal(0, 0.55)*(R.uniform(smin, smax) if k < 2 else R.uniform(0.25, 0.8)); q *= (1.0, 1.15, 0.55)[k]*(1+0.02*r[i])*(min(1.0, 0.26+0.10*r[i]) if k == 0 else 1.0); o.matrix_world = T3(x[i], y[i], z[i]-(0.012, 0.02, 0.06)[k]*q) @ Rz(R.rand()*6.28) @ Rx(R.uniform(-0.2, 0.2) if k == 0 else 0) @ Matrix.Scale(q, 4); bpy.context.scene.collection.objects.link(o)
def bushes(pts, seed=0, s0=0.8, s1=1.5, lod="LOD2", kind="searsia_burchellii"):
    """河谷边的大灌木"""
    ld = B.land(); R = np.random.RandomState(seed); ob = prop(kind, lod)
    for x, y in pts: o = ob[R.randint(len(ob))].copy(); k = R.uniform(s0, s1); o.matrix_world = T3(x, y, float(ld(x, y))-0.05) @ Rz(R.rand()*6.28) @ Matrix.Scale(k, 4); bpy.context.scene.collection.objects.link(o)

def wadibank(u0, u1, n, seed=3):
    """河谷两岸灌木的位置"""
    R = np.random.RandomState(seed); W = WADI; o = []
    for i in range(n): u = R.uniform(u0, u1); sg = R.choice((-1, 1)); v = sg*(17+abs(R.normal(0, 7))); k = int(np.argmin(np.abs(W.t-u))); o.append((W.p[k, 0]-W.n[k, 1]*v, W.p[k, 1]+W.n[k, 0]*v))
    return o

# ================================================================ 渲染
def setup(w, h, spp, bounces, shutter):
    lib.setup(w, h, spp, bounces, shutter); vl = bpy.context.scene.view_layers[0]; vl.use_pass_normal = True; vl.use_pass_z = True; vl.use_pass_diffuse_color = True; r = bpy.context.scene.render; r.use_border = False; r.use_crop_to_border = False
def keys(o, m0, m1, shutter, fr=10):
    if o.rotation_mode != "QUATERNION": o.rotation_mode = "QUATERNION"
    o.animation_data_clear(); l0, q0, s0 = m0.decompose(); l1, q1, s1 = m1.decompose()
    if q0.dot(q1) < 0: q1 = -q1
    o.scale = s0
    if shutter <= 0 or ((l1-l0).length < 1e-5 and abs(q0.dot(q1)) > 1-1e-10): o.location = l0; o.rotation_quaternion = q0; return
    for f, l, q in ((fr-shutter/2, l0, q0), (fr+shutter/2, l1, q1)): o.location = l; o.rotation_quaternion = q; o.keyframe_insert("location", frame=f); o.keyframe_insert("rotation_quaternion", frame=f)
class Scene:
    """一个镜头的场景。S：shots2.Shot"""
    def __init__(s, S, w, h, spp, bounces=3, only=None):
        s.S = S; s.w, s.h, s.spp = w, h, spp; lib.new(); _pr.clear(); B._toss.clear(); Rig.TRK.clear(); ld = B.land(); sc = bpy.context.scene; T0, T1 = S.T(0), S.T(S.dur); s.sky = lib.sky(S.sky, SUN_AZ if S.sun is None else S.sun[0], strength=S.sky_k, sun=S.sun_c, sun_e=S.sun_e, sun_el=SUN_EL if S.sun is None else S.sun[1], sun_ang=0.55); C0 = np.array(S.cam(S.dur/2)[0].translation); s.rigs = []; P = []; fr = []
        for uid in S.units: u = B.UN[uid]; d = min(np.linalg.norm(u.pos(S.T(t))-np.array(S.cam(t)[0].translation)) for t in np.linspace(0, S.dur, 7)); s.rigs.append(Rig(u, near=d < S.nearr, cits=S.cits if uid == S.units[0] else None))
        for uid in S.tracks if S.tracks is not None else S.units:      # 车辙：近处走过的路
            u = B.UN[uid]
            for l0, l1 in zip(u.legs, u.legs[1:]+[(1e9,)]):
                if l0[0] > T1: continue
                q = l0[1].p[::20]; dd = min(np.hypot(q[:, 0]-c[0], q[:, 1]-c[1]).min() for c in [np.array(S.cam(t)[0].translation) for t in (0, S.dur)])
                if dd < S.trackr: P.append(l0[1]); fr.append((u, l0, l1[0]))
        P, fr = P[:10], fr[:10]; s.trk = fr; mat = ground(len(P), S.rip); c, az, fov, near, nr, na = S.mesh(); terrain(ld, c, az, fov, mat, near=near, far=S.far, nr=nr, na=na, paths=P, rip_geo=S.ripgeo, dense=S.dense)
        if S.lit: q = dict(S.lit); n_ = q.pop('n'); litter(np.array(q.pop('c', c)), q.pop('az', az), q.pop('spread', fov/2*0.95), q.pop('r0', 2.5), q.pop('r1', 60.0), n_, seed=q.pop('seed', len(S.name)*7+int(abs(S.T0))), avoid=[l[1] for u in s.S.units for l in B.UN[u].legs if l[0] <= T1], **q)
        if S.bsh: bushes([q for q in wadibank(*S.bsh) if min(np.hypot(q[0]-np.array(S.cam(t)[0].translation)[0], q[1]-np.array(S.cam(t)[0].translation)[1]) for t in (0, S.dur)) > 24], seed=5)
        if S.noant:
            for g in s.rigs:
                for k in list(g.ant): bpy.data.objects.remove(g.o.pop(k))
                g.ant = {}
        s.rigs += [r for r in (S.extra(sys.modules[__name__]) or [])] if S.extra else []
        cd = bpy.data.cameras.new("Cam"); s.cam = bpy.data.objects.new("Cam", cd); sc.collection.objects.link(s.cam); sc.camera = s.cam; cd.sensor_width = 36.0; cd.clip_start = 0.02; cd.clip_end = 30000; sc.world.mist_settings.start = 0; sc.world.mist_settings.depth = MIST; sc.world.mist_settings.falloff = "LINEAR"; nodes.cheapen(); s.bounces = bounces
    def frame(s, t, path, M=None, lens=None, w=None, h=None, spp=None, border=None, shutter=None, hide=()):
        """渲一张。border=(x0,y0,x1,y1) 像素（左上原点）：只渲这一块"""
        S = s.S; sc = bpy.context.scene; r = sc.render; sh = S.shutter if shutter is None else shutter; W, H = w or s.w, h or s.h
        if getattr(s, "_cfg", None) != (W, H, spp or s.spp, sh): setup(W, H, spp or s.spp, s.bounces, sh); s._cfg = (W, H, spp or s.spp, sh)
        T = S.T(t); dT = sh/2/FPS*S.rate; ta, tb = t-sh/2/FPS, t+sh/2/FPS; fr = 10; sc.frame_start, sc.frame_end = 1, 20; cd = s.cam.data
        if M is None: (m0, l0), (m1, l1) = S.cam(ta), S.cam(tb); keys(s.cam, m0, m1, sh); cd.lens = S.cam(t)[1]
        else: s.cam.animation_data_clear(); s.cam.matrix_world = M; cd.lens = lens
        if S.fstop: cd.dof.use_dof = True; cd.dof.aperture_fstop = S.fstop; cd.dof.focus_distance = S.focus(t); cd.dof.aperture_blades = 7
        for g in s.rigs:
            off = g in hide
            if off or g.u is None or True:
                a = {k: HIDE for k in g.o} if off else {k: mt(v) for k, v in g.pose(T-dT).items()}; b = a if off else {k: mt(v) for k, v in g.pose(T+dT).items()}
            for k, o in g.o.items(): keys(o, a.get(k, HIDE), b.get(k, HIDE), sh)
            if off: continue
            g.look(T); g.deform(T-dT, T+dT)
            if getattr(g, "tr", None):
                for sd in g.tr:
                    sk = g.o["track"+sd].data.shape_keys; sk.animation_data_clear(); kb = sk.key_blocks["b"]
                    for f, v in ((fr-sh/2, 0.0), (fr+sh/2, 1.0)): kb.value = v; kb.keyframe_insert("value", frame=f)
        sg = bpy.data.materials.get("sand").node_tree.nodes; px = sg.get("PXM")
        if px: px.outputs[0].default_value = 36.0/cd.lens/W
        for k, (u, l0, T1) in enumerate(s.trk): q = [l0[2](x) for x in np.linspace(max(l0[0], T-400), min(T, T1), 120)]; v = sg.get(f"TRAIL{k}"); v.outputs[0].default_value = max(q)+(2.2 if u.v(T) <= 0 else -2.0); sg.get(f"TRAIL0_{k}").outputs[0].default_value = min(q)-3.0 if l0[0] > -1e8 else -1e6
        r.use_border = r.use_crop_to_border = border is not None
        if border is not None: x0, y0, x1, y1 = border; r.border_min_x, r.border_max_x, r.border_min_y, r.border_max_y = x0/W, x1/W, 1-y1/H, 1-y0/H
        sc.cycles.seed = int(t*24)*7+1; sc.frame_set(fr); r.filepath = path[:-4]+".part"; r.use_overwrite = True; bpy.ops.render.render(write_still=True); q_ = next(a for a in (path[:-4]+".part.exr", path[:-4]+".part", path[:-4]+".exr") if os.path.exists(a)); os.replace(q_, path) if q_ != path else None      # 写完才改名：合成那边不会读到半张
def rects(S, C, W, H, T, rigs, pad=10):
    """这一帧里每辆在动的车（连影子）占画面哪一块；挨着的并起来"""
    M, ln = C; Mi = np.linalg.inv(np.array(M)); tx = 18.0/ln; out = []
    for g in rigs:
        if getattr(g, "only", None) == "cits": Q = [g.u.pose(T)["turret"]]; pts = np.array([[x, y, z] for x in (-0.86, -0.02) for y in (-1.25, -0.42) for z in (0.86, 1.46)]); g_ = None
        elif g.u is not None: hx, hy, hz = g.u.K["half"]; Q = [g.u.hull(T)]; pts = np.array([[x, y, z] for x in (-hx, hx) for y in (-hy, hy+2.2) for z in (0, hz+0.6)]); g_ = g.u.muzzle(T)[0]
        else: j = g.j; lo, hi = np.array(j["lo"]), np.array(j["hi"]); Q = [g.fn(T)]; pts = np.array([[x, y, z] for x in (lo[0]*1.15, hi[0]*1.15) for y in (lo[1]*1.1, hi[1]*1.1) for z in (lo[2], hi[2]*1.1)]); g_ = None
        p = pts@Q[0][:3, :3].T+Q[0][:3, 3]; p = np.vstack([p]+([g_[None]] if g_ is not None else []))
        for k_, (f_, T_) in getattr(g, "own", {}).items():      # 断开的那几块也要框进来
            if T > T_: (l_, h_), M_ = g.box[k_], f_(T); p = np.vstack([p, np.array([[x, y, z] for x in (l_[0], h_[0]) for y in (l_[1], h_[1]) for z in (l_[2], h_[2])])@M_[:3, :3].T+M_[:3, 3]])
        if g.u is not None and getattr(g, "only", None) is None: gz = Q[0][2, 3]; s_ = p-SUN*((p[:, 2]-gz)/SUN[2])[:, None]; p = np.vstack([p, s_])
        if g.u is not None and g.u.dead and g.u.dead[1] == "cook" and T > g.u.dead[0]: c = toss(g.u, T)[:3, 3]; p = np.vstack([p, c+np.array([[a, b, d] for a in (-6, 6) for b in (-6, 6) for d in (-3, 3)])])
        c = p@Mi[:3, :3].T+Mi[:3, 3]; ok = c[:, 2] < -0.5
        if not ok.any(): continue
        if not ok.all() and getattr(g, "only", None) is None and np.linalg.norm(Q[0][:3, 3]-np.array(M)[:3, 3]) < 16: out.append([0, 0, W, H]); continue      # 贴着镜头过去的：整张渲
        c = c[ok]; x = (c[:, 0]/-c[:, 2]/tx*0.5+0.5)*W; y = (0.5-c[:, 1]/-c[:, 2]/(tx*H/W)*0.5)*H; r = [math.floor(x.min())-pad, math.floor(y.min())-pad, math.ceil(x.max())+pad, math.ceil(y.max())+pad]; r = [max(0, r[0]), max(0, r[1]), min(W, r[2]), min(H, r[3])]
        if r[2]-r[0] > 6 and r[3]-r[1] > 6: out.append(r)
    ch = True
    while ch:
        ch = False
        for i in range(len(out)):
            for j in range(i+1, len(out)):
                a, b = out[i], out[j]; u = [min(a[0], b[0]), min(a[1], b[1]), max(a[2], b[2]), max(a[3], b[3])]; A = lambda q: (q[2]-q[0])*(q[3]-q[1])
                if A(u) < 1.25*(A(a)+A(b))+80000: out[i] = u; out.pop(j); ch = True; break
            if ch: break
    return out
def sig(rigs, S, t):
    """这一帧里动的东西摆成什么样（含快门开合两头）：和上一次渲的一模一样，就不用再渲"""
    dT = S.shutter/2/FPS*S.rate; o = []
    for g in rigs:
        for T in (S.T(t)-dT, S.T(t)+dT):
            P = g.pose(T); o += [np.round(P[k], 4).tobytes() for k in sorted(P) if k not in ("antL", "antR")]
        if g.u is not None and g.u.dead and g.u.dead[0] < S.T(t) < g.u.dead[0]+10: o.append(round(S.T(t)*4))      # 正在烧黑
    return hash(tuple(o))
def moving(g, S):
    if g.u is None: return True
    a = [g.pose(S.T(t)) for t in np.linspace(0, S.dur, 13)]; g.only = None; still = not any(np.abs(a[0][k]-q[k]).max() > 2e-3 for q in a[1:] for k in ("hull", "turret", "gun"))
    if still and g.cits: g.only = "cits"; return True
    return any(np.abs(a[0][k]-q[k]).max() > 2e-3 for q in a[1:] for k in ("hull", "turret", "gun")) or (g.u.kind in ("pantsir", "hq17") and B.radar(g.u, S.T(0)) != B.radar(g.u, S.T(S.dur))) or g.cits or (g.u.dead and S.T(0)-9 < g.u.dead[0] < S.T(S.dur))
_px = {}
def rgb(p):
    import OpenEXR
    for part in OpenEXR.File(p).parts:
        for k, c in part.channels.items():
            if "ombined" in k: return np.nan_to_num(c.pixels[..., :3].astype(np.float32))
def agrees(p, plate, r):
    """小块四边一圈应该和底板一样亮。渲染器偶尔会把地面弄丢（内存紧的时候），整块发黑——当场查出来"""
    if plate not in _px: _px.clear(); _px[plate] = rgb(plate)
    c = rgb(p); x0, y0 = r[0], r[1]; P = _px[plate][y0:y0+c.shape[0], x0:x0+c.shape[1]]; c = c[:P.shape[0], :P.shape[1]]; e = np.ones(c.shape[:2], bool); e[6:-6, 6:-6] = False; q = float(np.median((c[e].mean(-1)+1e-3)/(P[e].mean(-1)+1e-3))); return 0.8 < q < 1.25
def retry(sc, go, good, what):
    """渲一次、查一次；不对就把渲染器的缓存全扔掉重来，再不对就退出让流水线整个重开"""
    for k in range(3):
        go()
        if good(): return
        print("BAD", what, "第", k+1, "次", flush=True); bpy.context.scene.render.use_persistent_data = False; go(); sc._cfg = None
        if good(): return
    sys.exit(3)
def main():
    import argparse, shots2; ap = argparse.ArgumentParser(); ap.add_argument("shot"); ap.add_argument("--w", type=int, default=1920); ap.add_argument("--spp", type=int, default=0); ap.add_argument("--step", type=int, default=1); ap.add_argument("--frames"); ap.add_argument("--out"); ap.add_argument("--full", action="store_true"); a = ap.parse_args(sys.argv[1:]); t0 = time.time(); S = shots2.SH[a.shot]
    if S.map: print("SHOTDONE", a.shot); return
    H = S.hgt; w = a.w; h = int(round(H*w/1920/2))*2; spp = a.spp or S.spp; out = a.out or f"{F}/r2/{a.shot}"; os.makedirs(out, exist_ok=True); N = S.n; fl = eval(a.frames) if a.frames else list(range(0, N, a.step)); sc = Scene(S, w, h, spp, S.bounces); print("BUILD", a.shot, round(time.time()-t0, 1), "s", "rigs", len(sc.rigs), "trails", len(sc.trk), flush=True)
    if S.plate and not a.full:
        mv = [g for g in sc.rigs if moving(g, S)]
        for k, (M, ln, W, H_, t_) in enumerate(S.plates(w, h)):
            p = f"{out}/plate{k}.exr"
            if not os.path.exists(p): tic = time.time(); sc.frame(t_, p, M, ln, W, H_, spp=max(4, int(S.pspp*(a.spp/S.spp if a.spp else 1))), shutter=0.0, hide=[g for g in mv if getattr(g, "only", None) is None]); print("PLATE", a.shot, k, W, H_, round(time.time()-tic, 1), "s", flush=True)
        last = None
        for i in fl:
            t = i/FPS; k = S.which(t); M, ln, W, H_, _ = S.plates(w, h)[k]; jp = f"{out}/{i:04d}.json"
            if os.path.exists(jp): last = None; continue
            sg = (k, sig(mv, S, t))
            if last and last[0] == sg: json.dump(dict(plate=k, same=last[1], rects=[]), open(jp+".tmp", "w")); os.replace(jp+".tmp", jp); print("FR", a.shot, i, "/", N, "同", last[1], flush=True); continue
            last = (sg, i); tic = time.time(); R = rects(S, (M, ln), W, H_, S.T(t), mv)
            for j, q in enumerate(R): p = f"{out}/{i:04d}_{j}.exr"; retry(sc, lambda: sc.frame(t, p, M, ln, W, H_, border=q, spp=spp), lambda: agrees(p, f"{out}/plate{k}.exr", q), f"{a.shot} {i} {j}")
            json.dump(dict(plate=k, rects=R), open(jp+".tmp", "w")); os.replace(jp+".tmp", jp); print("FR", a.shot, i, "/", N, "crops", len(R), [((q[2]-q[0]), (q[3]-q[1])) for q in R], round(time.time()-tic, 1), "s", flush=True)
    elif S.step and not a.full:      # 背景隔几帧一张，动的东西每帧一小块
        air = [g for g in sc.rigs if g.u is None]; B_ = sorted(set(range(0, N, S.step)) | {N-1})
        def bg(k):
            p = f"{out}/bg{k:04d}.exr"
            if not os.path.exists(p): md = lambda: float(np.median(rgb(p)[h//2:].mean(-1))); tic = time.time(); retry(sc, lambda: sc.frame(k/FPS, p, hide=air), lambda: _px.get("md") is None or md() > 0.45*_px["md"], f"{a.shot} bg{k}"); _px["md"] = md(); print("BG", a.shot, k, "/", N, round(time.time()-tic, 1), "s", flush=True)
        for i in fl:
            jp = f"{out}/{i:04d}.json"
            if os.path.exists(jp): continue
            k0 = max(q for q in B_ if q <= i); k1 = min(q for q in B_ if q >= i); bg(k0); bg(k1); tic = time.time(); t = i/FPS; C_ = S.cam(t); R = rects(S, C_, w, h, S.T(t), air, 14) if air else []
            for j, q in enumerate(R): sc.frame(t, f"{out}/{i:04d}_{j}.exr", border=q)
            json.dump(dict(bg=[k0, k1], rects=R), open(jp+".tmp", "w")); os.replace(jp+".tmp", jp); print("FR", a.shot, i, "/", N, "crops", len(R), round(time.time()-tic, 1), "s", flush=True)
    else:
        for i in fl:
            p = f"{out}/{i:04d}.exr"
            if os.path.exists(p) and os.path.getsize(p) > 1000: continue
            md = lambda: float(np.median(rgb(p)[h//2:].mean(-1))); tic = time.time(); retry(sc, lambda: sc.frame(i/FPS, p), lambda: _px.get("md") is None or md() > 0.45*_px["md"], f"{a.shot} {i}"); _px["md"] = md(); print("FR", a.shot, i, "/", N, round(time.time()-tic, 1), "s", flush=True)
    open(f"{out}/done", "w").write("ok"); print("SHOTDONE", a.shot, flush=True)
if __name__ == "__main__": main()
