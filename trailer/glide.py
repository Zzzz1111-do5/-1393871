"""一镜到底 · 第二段：全黑里亮起一道光，镜头贴着 99A 的炮塔正面、炮管外侧往前滑到炮口外侧。10 拍。
天色一点点亮起来，和后面跟拍那段是同一片天、同一个太阳方向。  python glide.py test 输出.jpg 秒… | r"""
import sys; from look import *; from mats import NT; from mathutils import Quaternion; from scipy.interpolate import PchipInterpolator, CubicSpline
BT = 2/3; DUR = 10*BT; N = int(round(DUR*24)); AM, BL = (1.0, 0.56, 0.26), (0.46, 0.68, 1.0); HD = "kloppenheim_06_puresky_8k"; SAZ = 66.0
def ss(x, a=0., b=1.): t = min(max((x-a)/(b-a), 0), 1); return t*t*(3-2*t)
def wob(t, s, f=1.0): r = np.random.RandomState(s); return sum(0.6**i*math.sin(2*math.pi*f*(1+1.37*i)*t*(0.8+0.4*r.rand())+r.rand()*6.283) for i in range(4))/2.0
K = [(0.0, (1.02, 2.02, 2.36), (0.62, 1.56, 2.08), 50, 3), (1.6, (0.92, 2.36, 2.30), (0.40, 1.95, 1.98), 46, 2), (3.2, (0.62, 3.25, 2.06), (0.02, 3.95, 1.84), 40, 3), (5.0, (0.50, 5.05, 2.00), (0.0, 6.10, 1.83), 34, 1), (DUR, (0.44, 6.42, 1.95), (0.0, 7.90, 1.80), 28, 0)]
T_ = np.array([k[0] for k in K]); fp = CubicSpline(T_, np.array([k[1] for k in K]), bc_type="natural"); fg = CubicSpline(T_, np.array([k[2] for k in K]), bc_type="natural"); fl = PchipInterpolator(T_, [k[3] for k in K]); fr = PchipInterpolator(T_, [k[4] for k in K])
class Glide:
    """先是一道贴着装甲擦过来的日光，天再慢慢亮透；最后一格和跟拍那段第一格是同样的天、太阳、机位"""
    def __init__(s):
        s.o, s.j = append("ztz99a2"); props(s.o.values(), dust=.55); s.r = area("rim", (0, 0, 3), (0, 0, 0), .40, 20, BL, .5); s.cam = cam((0, 0, 3), (0, 0, 0), 45, 2.8, 1.0); s.mv = [s.r, s.cam]
        J = json.load(open(os.environ["FILM"]+"/assets/sky.json"))[HD]; w = bpy.data.worlds.new("W"); bpy.context.scene.world = w; w.use_nodes = True; T = NT(w.node_tree); T.t.nodes.clear(); out = T.n("ShaderNodeOutputWorld"); s.bg = T.n("ShaderNodeBackground"); T.L(s.bg.outputs[0], out.inputs[0]); mp = T.n("ShaderNodeMapping"); T.L(T.n("ShaderNodeTexCoord").outputs["Generated"], mp.inputs[0]); mp.inputs["Rotation"].default_value = (0, 0, J["th"]-math.radians(SAZ)); e = T.n("ShaderNodeTexEnvironment"); e.image = bpy.data.images.load(f"{os.environ['FILM']}/assets/ph/hdri/{HD}.hdr"); T.L(mp.outputs[0], e.inputs[0]); T.L(T.mix(1.0, e.outputs[0], (14.0,)*3, "DARKEN"), s.bg.inputs[0]); w.cycles.sampling_method = "NONE"
        gm = bpy.data.materials.new("gnd"); gm.use_nodes = True; gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (.42, .35, .27, 1); gm.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = .95; bpy.ops.mesh.primitive_plane_add(size=6000, location=(0, 0, 0)); bpy.context.object.data.materials.append(gm); bpy.context.object.visible_camera = False
        el = math.radians(8.0); d = Vector((math.cos(el)*math.cos(math.radians(SAZ)), math.cos(el)*math.sin(math.radians(SAZ)), math.sin(el))); L = bpy.data.lights.new("Sun", "SUN"); L.color = (1.0, .82, .60); L.angle = math.radians(.55); s.sun = bpy.data.objects.new("Sun", L); s.sun.rotation_euler = d.to_track_quat("Z", "Y").to_euler(); bpy.context.scene.collection.objects.link(s.sun)
        # 远景：跟拍那段在炮口旁边拍的一张宽图，立在两百多米外
        R = 250.0; W_ = 2*R*18/9.0; H_ = W_*804/1920; me = bpy.data.meshes.new("bd"); me.from_pydata([(-W_/2, 10+R, 1.95-H_/2), (W_/2, 10+R, 1.95-H_/2), (W_/2, 10+R, 1.95+H_/2), (-W_/2, 10+R, 1.95+H_/2)], [], [(0, 1, 2, 3)]); me.uv_layers.new(name="u").data.foreach_set("uv", [0, 0, 1, 0, 1, 1, 0, 1]); bd = bpy.data.objects.new("bd", me); bpy.context.scene.collection.objects.link(bd); m = bpy.data.materials.new("bd"); m.use_nodes = True; T = NT(m.node_tree); T.t.nodes.clear(); s.em = T.n("ShaderNodeEmission"); im = T.n("ShaderNodeTexImage"); im.image = bpy.data.images.load(S_+"/tex/plate.hdr"); T.L(T.n("ShaderNodeTexCoord").outputs["UV"], im.inputs[0]); T.L(im.outputs[0], s.em.inputs[0]); T.L(s.em.outputs[0], T.n("ShaderNodeOutputMaterial").inputs[0]); me.materials.append(m)
        for k in ("diffuse", "glossy", "shadow", "transmission", "volume_scatter"): setattr(bd, "visible_"+k, False)
    def pose(s, t):
        u = min(max(t, 0), DUR); P, g = fp(u), fg(u); e = ss(u, DUR-1.0, DUR); P = P+(np.array([wob(t*5, 1), wob(t*5, 2), wob(t*5, 3)])*.0014+np.array([wob(t, 4, .5), wob(t, 5, .5), wob(t, 6, .5)])*.009)*(1-e); s.cam.location = P; s.cam.rotation_quaternion = (Vector(P)-Vector(g)).to_track_quat("Z", "Y") @ Quaternion((0, 0, 1), math.radians(float(fr(u)))); s.cam.data.lens = float(fl(u)); D = float(np.linalg.norm(P-g)); s.cam.data.dof.focus_distance = min(D, 1.15); s.cam.data.dof.aperture_fstop = 2.8+5.0*e
        at = np.array([0.0, P[1]+.75, 1.85]) if u > 2.4 else g; R = P+np.array([1.0, .5, .7]); s.r.location = R; s.r.rotation_euler = Vector(R-at).to_track_quat("Z", "Y").to_euler(); s.r.data.energy = 30*ss(t, .0, 1.0)*(1-.88*ss(t, 2.6, 5.0)); s.sun.data.energy = 14.5*ss(t, .3, 3.4)**1.8; k = ss(t, 1.8, 5.9)**2.2; s.bg.inputs[1].default_value = .004+.85*k; s.em.inputs[1].default_value = .002+k
def tone(C):
    """和跟拍那段用同一套显影"""
    sys.path.insert(0, os.environ["W"]+"/tools/film") if os.environ["W"]+"/tools/film" not in sys.path else None; import comp; return np.clip(comp.agx((np.maximum(C, 0)*.46*np.array([1.02, 1.0, .975])).astype(np.float32), 1.12, 1.42, 0.0), 0, 1)
def build(w, spp): sc = reset(w, int(round(w*0.41875/2))*2, spp, 3, 0.025); return sc, Glide()
if __name__ == "__main__":
    import cv2
    if sys.argv[1] == "test":
        sc, s = build(480, 8); im = []
        for a in sys.argv[3:]: s.pose(float(a)); p = f"{S_}/test/gl.exr"; shoot(sc, p); q = (tone(rexr(p)["C"])[..., ::-1]*255).astype(np.uint8).copy(); cv2.putText(q, a, (6, 18), 0, .5, (255, 255, 255), 1, cv2.LINE_AA); im.append(q)
        while len(im) % 3: im.append(np.zeros_like(im[0]))
        cv2.imwrite(sys.argv[2], np.vstack([np.hstack(im[i:i+3]) for i in range(0, len(im), 3)]), [1, 92])
    else:
        A_ = dict(q.split("=") for q in sys.argv[2:]); st_ = int(A_.get("step", 2)); d = f"{S_}/take/{A_.get('out', 'b')}"; os.makedirs(d, exist_ok=True); sc, s = build(int(A_.get("w", 1536)), int(A_.get("spp", 8)))
        for i in [i for i in range(N) if i % st_ == 0 or i == N-1]:
            p = f"{d}/{i:04d}.exr"
            if os.path.exists(p): continue
            for o in s.mv: o.animation_data_clear()
            for f, u in ((9.75, i/24-.5/48), (10.25, i/24+.5/48)):
                s.pose(u)
                for o in s.mv: o.keyframe_insert("location", frame=f); o.keyframe_insert("rotation_quaternion" if o.rotation_mode == "QUATERNION" else "rotation_euler", frame=f)
            s.pose(i/24); sc.render.use_motion_blur = True; sc.render.motion_blur_shutter = .5; sc.frame_set(10); sc.cycles.seed = i; r = sc.render.image_settings; r.file_format = "OPEN_EXR"; r.color_depth = "16"; sc.render.filepath = p+".tmp.exr"; t0 = time.time(); bpy.ops.render.render(write_still=True); os.replace(p+".tmp.exr", p); print("渲 b", i, N, round(time.time()-t0, 1), flush=True)
