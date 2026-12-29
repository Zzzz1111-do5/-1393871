"""用 Cycles 看载具 / 零件的成品（太阳 + 天空 + 沙地）：贴图就是游戏里那几张。要 bpy。
  python vehshot.py kit 输出.png [w=1800 h=1300 spp=32]                       零件库摆一地
  python vehshot.py veh <键> 输出.png [yaw=35 pitch=12 dist=1 at=x,y,z fov=30 det=1 turret=0]   一辆车（filmtex 烘好的 + vehdet 的细节）"""
import sys, os, math, json, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import bpy
KT = os.environ.get("KITTEX", "/tmp/kittex")
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene; r = sc.render; r.engine = "CYCLES"; c = sc.cycles; c.device = "CPU"; c.use_denoising = True; c.denoiser = "OPENIMAGEDENOISE"; c.max_bounces = 5; c.use_adaptive_sampling = True; c.adaptive_threshold = .02; r.threads_mode = "AUTO"; sc.view_settings.view_transform = "AgX"; sc.view_settings.look = "AgX - Medium High Contrast"; return sc
def img(p, srgb):
    i = bpy.data.images.load(p, check_existing=True); i.colorspace_settings.name = "sRGB" if srgb else "Non-Color"; return i
def pbr(name, d, ext="png", tint=None):
    """c n r m 四张 → 材质；tint：颜色再乘一个（线性）"""
    m = bpy.data.materials.new(name); m.use_nodes = True; t = m.node_tree; b = t.nodes["Principled BSDF"]; T = lambda f, s: (lambda n: (setattr(n, "image", img(f"{d}/{f}.{ext}", s)), n)[1])(t.nodes.new("ShaderNodeTexImage")); c = T("c", True); out = c.outputs[0]
    if tint is not None: x = t.nodes.new("ShaderNodeMix"); x.data_type = "RGBA"; x.blend_type = "MULTIPLY"; x.inputs[0].default_value = 1; x.inputs[7].default_value = (*tint, 1); t.links.new(out, x.inputs[6]); out = x.outputs[2]
    t.links.new(out, b.inputs["Base Color"]); n = T("n", False); k = t.nodes.new("ShaderNodeNormalMap"); t.links.new(n.outputs[0], k.inputs[1]); t.links.new(k.outputs[0], b.inputs["Normal"]); t.links.new(T("r", False).outputs[0], b.inputs["Roughness"]); t.links.new(T("m", False).outputs[0], b.inputs["Metallic"]); cull(t, b); return m
def cull(t, b):
    """背面不画（同游戏）：原模型有的外皮正反贴着两张面"""
    o = next(n for n in t.nodes if n.type == "OUTPUT_MATERIAL"); g = t.nodes.new("ShaderNodeNewGeometry"); x = t.nodes.new("ShaderNodeMixShader"); tr = t.nodes.new("ShaderNodeBsdfTransparent"); t.links.new(g.outputs["Backfacing"], x.inputs[0]); t.links.new(b.outputs[0], x.inputs[1]); t.links.new(tr.outputs[0], x.inputs[2]); t.links.new(x.outputs[0], o.inputs[0])
def flat(name, col, rough=.6, metal=0): m = bpy.data.materials.new(name); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]; b.inputs["Base Color"].default_value = (*col, 1); b.inputs["Roughness"].default_value = rough; b.inputs["Metallic"].default_value = metal; return m
def mesh(name, P, N, UV, mat, S=1.0):
    """三角形汤 → 物体；模型坐标 y 朝上 → Blender z 朝上；UV 的 v 往下 → 翻过来"""
    n = len(P); V = (np.asarray(P, float)*S).reshape(-1, 3)[:, [0, 2, 1]]*[1, -1, 1]; me = bpy.data.meshes.new(name); me.vertices.add(3*n); me.vertices.foreach_set("co", V.astype(np.float32).ravel()); me.loops.add(3*n); me.loops.foreach_set("vertex_index", np.arange(3*n, dtype=np.int32)); me.polygons.add(n); me.polygons.foreach_set("loop_start", np.arange(0, 3*n, 3, dtype=np.int32)); me.polygons.foreach_set("use_smooth", np.ones(n, bool)); u = me.uv_layers.new(name="u"); q = np.asarray(UV, float).reshape(-1, 2).copy(); q[:, 1] = 1-q[:, 1]; u.data.foreach_set("uv", q.astype(np.float32).ravel()); me.update()
    nn = np.asarray(N, float).reshape(-1, 3)[:, [0, 2, 1]]*[1, -1, 1]; me.normals_split_custom_set(nn.astype(np.float32).tolist()); me.materials.append(mat); o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o); return o
def light(sc, az=232, el=26, sun=4.2, sky=.9):
    s = bpy.data.lights.new("sun", "SUN"); s.energy = sun; s.angle = math.radians(.7); s.color = (1, .93, .82); o = bpy.data.objects.new("sun", s); a, e = math.radians(az), math.radians(el); from mathutils import Vector; d = Vector((math.cos(a)*math.cos(e), math.sin(a)*math.cos(e), math.sin(e))); o.rotation_euler = d.to_track_quat("Z", "Y").to_euler(); sc.collection.objects.link(o); w = bpy.data.worlds.new("w"); w.use_nodes = True; t = w.node_tree; bg = t.nodes["Background"]; g = t.nodes.new("ShaderNodeTexGradient"); tc = t.nodes.new("ShaderNodeTexCoord"); mp = t.nodes.new("ShaderNodeMapping"); mp.inputs["Rotation"].default_value = (0, math.radians(90), 0); cr = t.nodes.new("ShaderNodeValToRGB"); cr.color_ramp.elements[0].position = .0; cr.color_ramp.elements[0].color = (.30, .43, .66, 1); cr.color_ramp.elements[1].position = .52; cr.color_ramp.elements[1].color = (.80, .76, .68, 1); e_ = cr.color_ramp.elements.new(.56); e_.color = (.42, .33, .23, 1); t.links.new(tc.outputs["Generated"], mp.inputs[0]); t.links.new(mp.outputs[0], g.inputs[0]); t.links.new(g.outputs[0], cr.inputs[0]); t.links.new(cr.outputs[0], bg.inputs[0]); bg.inputs[1].default_value = sky; sc.world = w
def cam(sc, eye, at, fov, w, h):
    from mathutils import Vector; c = bpy.data.cameras.new("c"); c.angle = math.radians(fov); c.clip_start = .01; c.clip_end = 500; o = bpy.data.objects.new("c", c); o.location = eye; o.rotation_euler = (Vector(eye)-Vector(at)).to_track_quat("Z", "Y").to_euler(); sc.collection.objects.link(o); sc.camera = o; sc.render.resolution_x, sc.render.resolution_y = w, h
def ground(z=0, size=60, col=(.40, .29, .18)): bpy.ops.mesh.primitive_plane_add(size=size, location=(0, 0, z)); o = bpy.context.object; o.data.materials.append(flat("g", col, .95)); return o
def shoot(sc, out, spp): sc.cycles.samples = spp; sc.render.filepath = out; sc.render.image_settings.file_format = "PNG" if out.endswith("png") else "JPEG"; sc.render.image_settings.quality = 92; bpy.ops.render.render(write_still=True)
def kit(out, o):
    import vehkit as vk; sc = reset(); light(sc); ground(0, 60, (.22, .22, .22)); pm = pbr("p", KT, tint=(.36, .38, .24)); rm = pbr("r", KT); only = o.get("only"); ks = [k for k in vk.K if not only or k in only.split(",")]; x = y = 0; row = 0; W = float(o.get("wide", 5.6)); mx = 0
    for k in ks:
        P, N, T, M = vk.get(k); lo, hi = P.reshape(-1, 3).min(0), P.reshape(-1, 3).max(0); w, d = hi[0]-lo[0], hi[2]-lo[2]
        if x+w > W: x = 0; y -= row+.10; row = 0
        off = np.array([x-lo[0], 0, -y-lo[2]]); [mesh(k, P[q]+off, N[q], T[q], m) for q, m in ((M, pm), (~M, rm)) if q.any()]; x += w+.09; row = max(row, d); mx = max(mx, x)
    cx, cy = mx/2, (y-row)/2; R = max(mx, -(y-row)*1.45)*.56; f = float(o.get("fov", 24)); D = R/math.tan(math.radians(f/2)); e = math.radians(float(o.get("pitch", 50))); cam(sc, (cx, cy-D*math.cos(e), D*math.sin(e)), (cx, cy, 0), f, int(o.get("w", 1800)), int(o.get("h", 1300))); shoot(sc, out, int(o.get("spp", 32)))
def palette(C, k=4):
    """漆面零件的染色归成几种（游戏里一种颜色一块网格）"""
    import cv2; X = np.cbrt(np.maximum(C, 1e-4)).astype(np.float32); k = min(k, len(np.unique(np.round(X, 2), axis=0))); cv2.setRNGSeed(2); _, l, _ = cv2.kmeans(X, k, None, (3, 60, 1e-4), 4, cv2.KMEANS_PP_CENTERS); l = l.reshape(-1); return l, np.stack([np.median(C[l == i], 0) for i in range(k)])
def single(c, e):
    """正反叠着两张的外皮：只留朝外看得见的那张（打包时也是这么去的）"""
    q = np.round(c.P.mean(1)/.0015).astype(np.int64); _, inv, cnt = np.unique(q, axis=0, return_inverse=True, return_counts=True); inv = inv.reshape(-1); two = np.where(cnt[inv] > 1)[0]; keep = np.ones(len(c.P), bool)
    if not len(two): return keep
    R = e.Rays(c.P[~np.isin(c.k, ["era"])]); d = e.cosdirs(c.n[two], 32, np.random.default_rng(1)); f = np.zeros(len(two))
    for w in [(1/3, 1/3, 1/3)]+[(a, b, 1-a-b) for a in (.06, .3, .6, .88) for b in (.06, .35, .7) if a+b < .95]: f = np.maximum(f, R.free(np.repeat((c.P[two]*np.array(w)[None, :, None]).sum(1)+c.n[two]*.004, 32, 0), d.reshape(-1, 3), 30.).reshape(-1, 32).mean(1))
    best = np.zeros(len(cnt)); np.maximum.at(best, inv[two], f); keep[two] = (f >= best[inv[two]]-1e-9) & (f > .01); return keep
def veh(key, out, o):
    import vehdet as vd; c = vd.load(key, True) if o.get("det", "1") != "0" else vd.Car(key); [print("  !", w) for w in c.warn]; sc = reset(); light(sc, float(o.get("az", 235)), float(o.get("el", 30)), 4.4, .85); d = f"{vd.FT}/veh_{key}"; ok = c.k != "era"
    if o.get("hide"): import re; ok &= np.array([re.match(o["hide"], g) is None for g in c.g])
    ok &= single(c, vd.e)
    m = pbr("base", d, "jpg"); q = ok & ~c.flat; mesh("base", c.P[q], c.N[q], c.UV[q], m)
    for col in np.unique(c.gc[ok & c.flat], axis=0): q = ok & c.flat & (c.gc == col).all(1); mesh("flat", c.P[q], c.N[q], c.UV[q], flat("f", vd.e.srgb2lin(col/255), .25 if col.sum() < 180 else .6))
    if c.items or c.lines:
        P, N, T, M, C, G = c.tri(); mesh("nat", P[~M], N[~M], T[~M], pbr("kit", KT)); l, pal = palette(C[M]); ix = np.where(M)[0]
        for i, t in enumerate(pal): mesh(f"pt{i}", P[ix[l == i]], N[ix[l == i]], T[ix[l == i]], pbr(f"pt{i}", KT, tint=np.clip(t/.70, 0, 1.4)))
        print(f"细节 {len(P)} 面，漆色 {len(pal)} 种")
    g = ground(0, 80); t = g.data.materials[0].node_tree; b = t.nodes["Principled BSDF"]; n = t.nodes.new("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = 90; n.inputs["Detail"].default_value = 8; bp = t.nodes.new("ShaderNodeBump"); bp.inputs["Strength"].default_value = .5; bp.inputs["Distance"].default_value = .02; t.links.new(n.outputs[0], bp.inputs["Height"]); t.links.new(bp.outputs[0], b.inputs["Normal"]); lo, hi = c.P[ok].reshape(-1, 3).min(0), c.P[ok].reshape(-1, 3).max(0); at = [float(x) for x in o["at"].split(",")] if "at" in o else [(lo[0]+hi[0])/2, (lo[1]+hi[1])/2*.9, (lo[2]+hi[2])/2]; R = np.linalg.norm(hi-lo)/2; f = float(o.get("fov", 28)); D = R/math.tan(math.radians(f/2))*float(o.get("dist", .8)); y, p = math.radians(float(o.get("yaw", 40))), math.radians(float(o.get("pitch", 14))); eye = np.array(at)+D*np.array([math.sin(y)*math.cos(p), math.sin(p), -math.cos(y)*math.cos(p)]); B = lambda v: (v[0], -v[2], v[1]); cam(sc, B(eye), B(at), f, int(o.get("w", 1600)), int(o.get("h", 900))); shoot(sc, out, int(o.get("spp", 24)))
if __name__ == "__main__":
    o = dict(a.split("=", 1) for a in sys.argv[2:] if "=" in a); p = [a for a in sys.argv[1:] if "=" not in a]
    if p[0] == "kit": kit(p[1], o)
    else: veh(p[1], p[2], o)
