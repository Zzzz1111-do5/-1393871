"""片尾：SABOT 五个钢字立在黑地上，从炉火一样的橙红慢慢冷成黑钢，和片头那块烧红的钢首尾呼应。
python title2.py test 输出.jpg 秒… | r [w=1536] [spp=10] [step=2]      字体 Big Shoulders Display 900（OFL，npm 的 @fontsource/big-shoulders-display）"""
import sys; A_ = sys.argv[:]; sys.argv = ["x"]; from line import *; from mats import NT; sys.argv = A_
from pic import film
DT_ = 9*BT; NT_ = int(round(DT_*24)); WORD = "SABOT"; CH = .36      # 字高 36 厘米：和流水线上的钢一个尺度，氧化皮的花纹才对
def hotsteel():
    """物体颜色红通道 = 多烫。正面是磨过的钢，侧面带黑皮；边角先凉"""
    m = bpy.data.materials.new("hs"); T, b, out = fresh(m); O = T.n("ShaderNodeTexCoord").outputs["Object"]; oi = T.n("ShaderNodeObjectInfo"); hot = T.sep(oi.outputs["Color"])[0]; rd = oi.outputs["Random"]; Os = T.vm("ADD", O, T.comb(T.mul(rd, 7.3), T.mul(rd, 3.1), T.mul(rd, 5.7))); P = T.sep(O); inv = lambda x: T.m("SUBTRACT", 1.0, x)
    ge = T.n("ShaderNodeNewGeometry"); bv = T.n("ShaderNodeBevel"); bv.samples = 6; bv.inputs["Radius"].default_value = .020; dt = T.n("ShaderNodeVectorMath"); dt.operation = "DOT_PRODUCT"; T.L(ge.outputs["Normal"], dt.inputs[0]); T.L(bv.outputs[0], dt.inputs[1]); edge = T.ss(inv(dt.outputs["Value"]), .004, .16); face = T.ss(T.mul(T.sep(ge.outputs["Normal"])[1], -1.0), .55, .85)
    D = lambda k: T.sep(box(T, load(DT+"/rgb.png", "Non-Color"), T.vm("SCALE", Os, scale=k)).outputs["Color"]); d1, d2 = D(4.0), D(.84); sm = box(T, load(DT+"/s.png", "Non-Color"), T.vm("SCALE", Os, scale=2.2)).outputs["Color"]
    n1 = T.noise(Os, 7.5, 9, .70); n2 = T.noise(Os, 78.0, 6, .66); n3 = T.noise(Os, 2.6, 3, .5); n4 = T.noise(T.comb(T.mul(P[0], 30), T.mul(P[1], 30), T.mul(P[2], 5.0)), 1.0, 5, .62); n5 = T.noise(Os, 16.0, 8, .66); br = T.noise(T.comb(T.mul(P[0], 5), T.mul(P[1], 90), T.mul(P[2], 420)), 1.0, 3, .6)
    sk = T.m("MAXIMUM", T.mul(T.ss(T.add(n1, T.mul(T.add(n2, -.5), .16)), .535, .580), .85), T.mul(T.ss(n2, .600, .660), .55)); burn = T.mul(face, inv(T.mul(sk, .55)))
    steel = T.vm("SCALE", (.330, .325, .320), scale=T.m("MULTIPLY_ADD", br, .45, .62)); scale_ = T.mix(T.ss(d2[2], .35, .75), (.036, .035, .035), (.074, .068, .064)); c = T.mix(burn, scale_, steel); c = T.mix(T.mul(edge, .75), c, (.66, .64, .61)); T.L(c, b.inputs["Base Color"])
    T.L(T.m("MAXIMUM", T.mul(burn, .96), T.mul(edge, .9)), b.inputs["Metallic"]); r = T.add(T.add(.62, T.mul(burn, -.32)), T.mul(T.add(sm, -.5), .30)); T.L(T.m("MAXIMUM", T.m("MINIMUM", r, .95), .14), b.inputs["Roughness"]); T.L(T.mul(burn, .6), b.inputs["Anisotropic"])
    # 皮下透亮，一头冷一头热，往下淌的条痕；边角和背光的侧面先暗
    tp = T.mul(T.mul(T.mul(inv(T.mul(sk, .58)), inv(T.mul(edge, .70))), T.add(.62, T.mul(face, .38))), T.add(T.add(.22, T.mul(n3, .92)), T.add(T.mul(T.add(n4, -.5), .85), T.mul(T.add(n5, -.5), .80))))
    hh = T.m("MINIMUM", T.m("MAXIMUM", T.mul(hot, T.add(.20, T.mul(tp, .95))), 0.0), 1.0); e = T.mix(T.ss(hh, .18, .95), (.42, .0055, .0004), (1.0, .150, .011)); T.L(e, b.inputs["Emission Color"]); T.L(T.mul(T.m("POWER", hh, 3.8), 2.7), b.inputs["Emission Strength"])
    bp = T.n("ShaderNodeBump"); bp.inputs["Strength"].default_value = .34; bp.inputs["Distance"].default_value = .0014; T.L(T.add(T.add(d1[0], T.mul(d2[0], .9)), T.add(T.mul(sk, .8), T.mul(T.mul(br, face), .5))), bp.inputs["Height"]); T.L(bp.outputs[0], b.inputs["Normal"]); return m
def ground():
    m = bpy.data.materials.new("fl"); T, b, out = fresh(m); O = T.n("ShaderNodeTexCoord").outputs["Object"]; d = T.sep(box(T, load(DT+"/rgb.png", "Non-Color"), T.vm("SCALE", O, scale=.7)).outputs["Color"]); n = T.noise(O, 3.1, 6, .6); T.L(T.mix(n, (.006, .006, .006), (.015, .014, .014)), b.inputs["Base Color"]); T.L(T.m("MAXIMUM", T.add(.13, T.add(T.mul(n, .30), T.mul(T.add(d[1], -.5), .20))), .06), b.inputs["Roughness"]); bp = T.n("ShaderNodeBump"); bp.inputs["Strength"].default_value = .25; bp.inputs["Distance"].default_value = .002; T.L(T.add(d[0], T.mul(n, .6)), bp.inputs["Height"]); T.L(bp.outputs[0], b.inputs["Normal"]); return m
class Card:
    def __init__(s):
        f = bpy.data.fonts.load(S_+"/f/assets/font/bigshoulders900.ttf"); hs = hotsteel(); s.L = []; x = 0; gap = .105
        for ch in WORD:
            c = bpy.data.curves.new("t", "FONT"); c.font = f; c.body = ch; c.align_x = "LEFT"; c.align_y = "BOTTOM"; c.size = 1.0; c.resolution_u = 24; o = bpy.data.objects.new("t", c); bpy.context.scene.collection.objects.link(o); bpy.context.view_layer.update(); v = np.array([tuple(q) for q in o.bound_box]); lo, hi = v.min(0), v.max(0); k = CH/(hi[1]-lo[1]); c.size = k; c.extrude = .045; c.bevel_depth = .0045; c.bevel_resolution = 3; w = (hi[0]-lo[0])*k; o.rotation_euler = (math.pi/2, 0, 0); o.location = (x-lo[0]*k, 0, -lo[1]*k+.0045); x += w+gap; c.materials.append(hs); s.L.append(o)
        W_ = x-gap; [setattr(o, "location", (o.location[0]-W_/2, 0, o.location[2])) for o in s.L]
        bpy.ops.mesh.primitive_plane_add(size=60, location=(0, 0, 0)); bpy.context.object.data.materials.append(ground())
        s.k = area("k", (0, -2, 2), (0, 0, .2), .05, 0, (1.0, .82, .62), 1.3); s.r = area("r", (2.3, 1.0, 1.15), (0, 0, .22), .10, 0, (.58, .74, 1.0), 1.5); s.r2 = area("r2", (-2.5, .8, 1.0), (0, 0, .22), .08, 0, (.58, .74, 1.0), 1.4); s.tp = area("tp", (0, .35, 1.9), (0, 0, .30), 2.2, 0, (.70, .82, 1.0), .05); s.f = area("f", (.6, -2.9, 1.7), (0, 0, .2), 1.6, 0, (1.0, .92, .82), .5); s.cam = cam((0, -6, .3), (0, 0, .2), 70, 4.0, 6.0)
    def heat(s, t, i): u = max(0.0, t-.75-.07*i); return 1.14*ss(t, .20+.045*i, .62+.045*i)*math.exp(-(u/1.55)**1.45)
    def pose(s, t):
        k = t/DT_; y = -5.15+.42*k; s.cam.location = (-1.15+.42*k, y, .40-.05*k); s.cam.rotation_quaternion = (Vector(s.cam.location)-Vector((0, 0, .165))).to_track_quat("Z", "Y"); s.cam.data.dof.focus_distance = float(np.linalg.norm(np.array(s.cam.location)-np.array([-.2, 0, .18])))
        out = 1-ss(t, DT_-.95, DT_-.12); x = -1.9+3.8*ss(t, 2.5, 5.3); e = ss(t, 2.45, 3.3)*out; s.k.location = (x, -1.15, .95); s.k.rotation_euler = Vector((.25*x, -1.15, .80)).to_track_quat("Z", "Y").to_euler(); s.k.data.energy = 36*e; q = ss(t, 1.7, 3.6)*out; s.r.data.energy = 30*q; s.r2.data.energy = 24*q; s.tp.data.energy = 10*q; s.f.data.energy = 9*ss(t, 3.4, 4.7)*out      # 光扫过去以后留一点正面光，五个字都看得清
        for i, o in enumerate(s.L): o.color = (s.heat(t, i)*out, 0, 0, 1)
def build_t(w, spp): sc = reset(w, int(round(w*0.41875/2))*2, spp, 4, 0.02); return sc, Card()
if __name__ == "__main__":
    import cv2
    if sys.argv[1] == "test":
        sc, s = build_t(int(os.environ.get("TW", "640")), 8); im = []
        for a in sys.argv[3:]: s.pose(float(a)); p = f"{S_}/test/ti.exr"; shoot(sc, p); q = (film(rexr(p)["C"])[..., ::-1]**(1/2.2)*255).astype(np.uint8).copy(); cv2.putText(q, a, (6, 18), 0, .5, (255, 255, 255), 1, cv2.LINE_AA); im.append(q)
        while len(im) % 2: im.append(np.zeros_like(im[0]))
        cv2.imwrite(sys.argv[2], np.vstack([np.hstack(im[i:i+2]) for i in range(0, len(im), 2)]), [1, 92])
    else:
        A2 = dict(q.split("=") for q in sys.argv[2:]); st_ = int(A2.get("step", 2)); d = f"{S_}/take/{A2.get('out', 't')}"; os.makedirs(d, exist_ok=True); sc, s = build_t(int(A2.get("w", 1536)), int(A2.get("spp", 10)))
        for i in [i for i in range(NT_) if i % st_ == 0 or i == NT_-1]:
            p = f"{d}/{i:04d}.exr"
            if os.path.exists(p): continue
            s.pose(i/24); sc.cycles.seed = i; r = sc.render.image_settings; r.file_format = "OPEN_EXR"; r.color_depth = "16"; sc.render.filepath = p+".tmp.exr"; t0 = time.time(); bpy.ops.render.render(write_still=True); os.replace(p+".tmp.exr", p); print("渲 t", i, NT_, round(time.time()-t0, 1), flush=True)
