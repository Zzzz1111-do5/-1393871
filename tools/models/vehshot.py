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
    t.links.new(out, b.inputs["Base Color"]); n = T("n", False); k = t.nodes.new("ShaderNodeNormalMap"); t.links.new(n.outputs[0], k.inputs[1]); t.links.new(k.outputs[0], b.inputs["Normal"]); t.links.new(T("r", False).outputs[0], b.inputs["Roughness"]); t.links.new(T("m", False).outputs[0], b.inputs["Metallic"]); return m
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
if __name__ == "__main__":
    o = dict(a.split("=", 1) for a in sys.argv[2:] if "=" in a); p = [a for a in sys.argv[1:] if "=" not in a]
    if p[0] == "kit": kit(p[1], o)
    else: import vehdet; vehdet.shot(p[1], p[2], o)
