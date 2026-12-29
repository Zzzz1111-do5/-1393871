"""一镜到底 · 第一段：流水线。成排弹体滑过来，镜头跟住一枚：裸钢 → 过漆房 → 压红圈 → 吊进木箱 → 合盖全黑。31 拍。
外形是最普通的炮弹样子，只当道具看。  python line.py test 输出.jpg 秒…    python line.py r [帧表达式]"""
import sys; from look import *; from mats import *; import bmesh; from mathutils import Quaternion; from scipy.interpolate import PchipInterpolator, CubicSpline
BT = 2/3; DUR = 31*BT; N = int(round(DUR*24)); AM, BL, WM = (1.0, 0.56, 0.26), (0.46, 0.68, 1.0), (1.0, 0.82, 0.62); V = 0.62      # 流水线每秒走多少米
def ss(x, a=0., b=1.): t = min(max((x-a)/(b-a), 0), 1); return t*t*(3-2*t)
def wob(t, s, f=1.0): r = np.random.RandomState(s); return sum(0.6**i*math.sin(2*math.pi*f*(1+1.37*i)*t*(0.8+0.4*r.rand())+r.rand()*6.283) for i in range(4))/2.0
def ob(name, me, m=None, loc=(0, 0, 0), rot=(0, 0, 0)): o = bpy.data.objects.new(name, me); o.location = loc; o.rotation_euler = rot; bpy.context.scene.collection.objects.link(o); (me.materials.append(m) if m and not me.materials else None); return o
def turn(name, prof, n=96, sm=35):
    """车出来的回转体，轴朝上；prof：[(高, 半径)]"""
    A = np.linspace(0, 2*math.pi, n, endpoint=False); co = [(r*math.cos(a), r*math.sin(a), z) for z, r in prof for a in A]; f = [(i*n+j, i*n+(j+1) % n, (i+1)*n+(j+1) % n, (i+1)*n+j) for i in range(len(prof)-1) for j in range(n)]; me = bpy.data.meshes.new(name); me.from_pydata(co, [], f); bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6); bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for q in bm.faces: q.smooth = True
    for e in bm.edges: e.smooth = not (len(e.link_faces) != 2 or e.calc_face_angle(0) > math.radians(sm))
    bm.to_mesh(me); bm.free(); return me
def cube(name, size, bev=0.004):
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1); [setattr(v, "co", Vector((v.co.x*size[0], v.co.y*size[1], v.co.z*size[2]))) for v in bm.verts]; bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bev, segments=2, affect="EDGES"); [setattr(f, "smooth", True) for f in bm.faces]
    for e in bm.edges: e.smooth = not (len(e.link_faces) != 2 or e.calc_face_angle(0) > math.radians(50))
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free(); return me
def mat(name, col, rough, met, tile=4.0, wear=0.6, coat=0.0, text=None):
    """金属 / 漆面；text：弹体上印的字（绕一圈的展开图）"""
    m = bpy.data.materials.new(name); T, b, out = fresh(m); O = T.n("ShaderNodeTexCoord").outputs["Object"]; d1 = T.sep(box(T, load(DT+"/rgb.png", "Non-Color"), T.vm("SCALE", O, scale=tile)).outputs["Color"]); d2 = T.sep(box(T, load(DT+"/rgb.png", "Non-Color"), T.vm("SCALE", O, scale=tile*.21)).outputs["Color"]); sm = box(T, load(DT+"/s.png", "Non-Color"), T.vm("SCALE", O, scale=tile*.55)).outputs["Color"]; c = T.vm("SCALE", col, scale=T.m("MULTIPLY_ADD", d2[2], 0.30, 0.80))
    if text is not None:
        P = T.sep(O); u = T.add(T.mul(T.m("ARCTAN2", P[1], P[0]), 1/(2*math.pi)), 0.5); im = T.img(text, T.comb(u, T.mul(P[2], 1/0.62), 0), "Non-Color", ext="CLIP"); q = T.sep(im.outputs["Color"]); k = T.mul(q[0], T.ss(d2[2], 0.05, 0.5, 0.55, 1.0)); c = T.mix(k, c, (0.78, 0.76, 0.70)); c = T.mix(q[1], c, (0.42, 0.035, 0.02))
    w = T.mul(d1[1], wear); c = T.mix(w, c, (0.50, 0.49, 0.47)); T.L(c, b.inputs["Base Color"]); r = T.add(rough, T.mul(T.add(sm, -0.5), 0.36)); T.L(T.m("MAXIMUM", T.m("MINIMUM", r, 0.95), 0.08), b.inputs["Roughness"]); T.L(T.m("MAXIMUM", met, T.mul(w, 0.8)), b.inputs["Metallic"]); b.inputs["Coat Weight"].default_value = coat; b.inputs["Coat Roughness"].default_value = 0.08; bp = T.n("ShaderNodeBump"); bp.inputs["Strength"].default_value = 0.22; bp.inputs["Distance"].default_value = 0.001; T.L(T.add(d1[0], T.mul(d2[0], .6)), bp.inputs["Height"]); T.L(bp.outputs[0], b.inputs["Normal"]); return m
def wood(name):
    m = bpy.data.materials.new(name); T, b, out = fresh(m); O = T.n("ShaderNodeTexCoord").outputs["Object"]; P = T.sep(O); g = T.noise(T.comb(T.mul(P[0], 40), T.mul(P[1], 2.2), T.mul(P[2], 40)), 1.0, 5, 0.6, 0.6); f = T.noise(O, 60, 4, 0.6); T.L(T.mix(g, (0.13, 0.075, 0.036), (0.34, 0.215, 0.115)), b.inputs["Base Color"]); b.inputs["Roughness"].default_value = 0.72; bp = T.n("ShaderNodeBump"); bp.inputs["Strength"].default_value = 0.35; bp.inputs["Distance"].default_value = 0.002; T.L(T.add(g, T.mul(f, .4)), bp.inputs["Height"]); T.L(bp.outputs[0], b.inputs["Normal"]); return m
def stencil():
    """弹体上只有一道红圈，不印字"""
    from PIL import Image, ImageDraw; w, h = 3072, 4096; im = Image.new("RGB", (w, h), 0); d = ImageDraw.Draw(im)
    d.rectangle((0, h-int(h*0.665), w, h-int(h*0.640)), fill=(0, 255, 0)); p = S_+"/tex/stencil.png"; im.save(p); return load(p, "Non-Color")
PR = [(0, 0), (0, .060), (.006, .068), (.030, .070), (.034, .0745), (.060, .0745), (.064, .072), (.300, .0725), (.360, .0720), (.420, .0670), (.480, .0560), (.530, .0420), (.565, .0290), (.580, .0235), (.582, .0200), (.606, .0170), (.614, .0110), (.616, 0)]
BOOTH, STAMP, LIFT = 6.4, 8.2, 9.7      # 漆房、压字、吊装在流水线上的位置（米）
T0 = (LIFT+0.6)/V      # 主角到头、流水线停下
class Line:
    def __init__(s):
        st = mat("steel", (0.46, 0.45, 0.44), 0.24, 1.0, wear=.8); dk = mat("dark", (0.07, 0.07, 0.072), 0.42, 0.7, wear=.5); pa = mat("paint", (0.040, 0.052, 0.030), 0.40, 0.0, wear=.35, coat=.25); pt = mat("painttext", (0.040, 0.052, 0.030), 0.40, 0.0, wear=.35, coat=.25, text=stencil()); s.m = (st, pa, pt); me = turn("sh", PR); s.sh = []; r = np.random.RandomState(2)
        # ---- 三条线，一枚接一枚；主角在中间那条
        s.cup = turn("cup", [(-.030, 0), (-.030, .098), (-.024, .102), (.012, .102), (.018, .096), (.018, .078), (.004, .076)], 64); s.cup.materials.append(dk)
        for ln, x in enumerate((-0.52, 0.0, 1.30, 1.82, -1.04)):
            for i in range(-16, 46):
                m2 = me.copy() if False else me; o = ob("s", m2); o.rotation_euler = (0, 0, r.uniform(0, 6.28) if (ln, i) != (1, 0) else math.radians(-90)); c = ob("c", s.cup); s.sh.append((o, c, x, i*0.36+(0.18 if ln % 2 else 0), (ln, i) == (1, 0)))
        me.materials.append(st)
        for o, c, x, y, h in s.sh: o.material_slots[0].link = "OBJECT"; o.material_slots[0].material = st
        rl = turn("roll", [(-.16, 0), (-.16, .026), (-.155, .030), (.155, .030), (.16, .026), (.16, 0)], 24); rl.materials.append(st); s.rl = []
        for x in (-1.04, -0.52, 0.0, 1.30, 1.82):
            for i in range(150 if x else 124): s.rl.append(ob("r", rl, None, (x, -4.2+i*0.115, -.062), (0, math.pi/2, 0)))
            for sg in (-1, 1): ob("rail", cube("rail", (.028, 18 if x else 14.5, .070)), dk, (x+sg*.185, 4.5 if x else 2.75, -.060))
            for i in range(60 if x else 46):
                for sg in (-1, 1): ob("bolt", (s.__dict__.setdefault("bm", turn("bolt", [(0, 0), (0, .009), (.006, .009), (.008, .006), (.008, 0)], 6, 20))), st, (x+sg*.200, -4+i*.30, -.060), (0, sg*math.pi/2, 0))
        ob("floor", cube("floor", (12, 30, .05)), dk, (0, 5, -.95))
        # ---- 漆房、压字机、吊臂、木箱
        [ob("bw", cube("bw", (.05, .80, 1.6)), dk, (x, BOOTH, .55)) for x in (-.27, 1.02)]; ob("bt", cube("bt", (1.34, .80, .06)), dk, (.375, BOOTH, 1.12)); [ob("fl", cube("fl", (1.30, .012, .22)), dk, (.375, BOOTH+sg*.40, .98)) for sg in (-1, 1)]; [area("bake", (x, BOOTH, .95), (0.05, BOOTH, .3), .03, 5.5, (1.0, .34, .08), .70) for x in (-.18, .22)]
        s.st = [ob("stamp", cube("stamp", (.16, .20, .34), .012), dk, (sg*.4, STAMP, .33)) for sg in (-1,)]; ob("arm", cube("arm", (.30, .07, .07)), st, (-.62, STAMP, .33)); ob("gan", cube("gan", (.09, .09, 1.9)), dk, (-.80, STAMP, .55))
        s.g = [ob("claw", cube("claw", (.030, .075, .20), .006), st, (0, 0, 9)) for _ in (0, 1)]; s.gb = ob("gb", cube("gb", (.26, .10, .07), .008), dk, (0, 0, 9)); s.gr = ob("rod", turn("rod", [(0, 0), (0, .020), (2.2, .020), (2.2, 0)], 32), st, (0, 0, 9))
        wd = wood("wood"); bx, by, bz = s.box = (0.0, LIFT+1.25, -.42); [ob("wb", cube("wb", z), wd, (bx+p[0], by+p[1], bz+p[2])) for z, p in (((.86, 1.0, .03), (0, 0, -.14)), ((.03, 1.0, .30), (-.43, 0, 0)), ((.03, 1.0, .30), (.43, 0, 0)), ((.86, .03, .30), (0, -.5, 0)), ((.86, .03, .30), (0, .5, 0)))]
        for x in (-.28, .28): q = ob("in", me, None, (bx+x, by-.31, bz-.045), (-math.pi/2, 0, 0)); q.material_slots[0].link = "OBJECT"; q.material_slots[0].material = pt
        [ob("sep", cube("sep", (.025, .96, .16)), wd, (bx+x, by, bz-.05)) for x in (-.14, .14)]; [ob("cr", cube("cr", (.80, .05, .09)), wd, (bx, by+y, bz-.10)) for y in (-.25, .22)]
        s.lid = ob("lid", cube("lid", (.90, 1.04, .035)), wd); [ob("lb", cube("lb", (.90, .09, .025)), wd, (0, y, .028)).__setattr__("parent", s.lid) for y in (-.32, .32)]
        # ---- 后面的暗处：立柱、吊轨、几盏远灯
        for i in range(12): [ob("col", cube("col", (.18, .18, 4.2)), dk, (x, -4+i*1.9, 1.1)) for x in (-2.3, 2.3)]
        for i in range(9): ob("beam", cube("beam", (4.8, .12, .16)), dk, (0, -3+i*1.9, 2.55))
        for i in range(40):
            m = bpy.data.materials.new("led"); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear(); e = nt.nodes.new("ShaderNodeEmission"); e.inputs[0].default_value = (*((1.0, .5, .16), (.55, .75, 1.0), (1.0, .16, .06))[r.choice(3, p=[.55, .33, .12])], 1); e.inputs[1].default_value = r.uniform(8, 40); nt.links.new(e.outputs[0], nt.nodes.new("ShaderNodeOutputMaterial").inputs[0]); ob("led", turn("led", [(0, 0), (0, .012), (.01, .008), (.012, 0)], 10), m, (r.choice((-1, 1))*r.uniform(1.6, 3.6), r.uniform(-3, 16), r.uniform(-.2, 2.4)))
        s.lt = [area("slit", (sg*1.15, -2.2+i*2.05, 1.75), (0, -2.2+i*2.05+.3, .25), 0.10, 46, AM if i % 2 else BL, 1.1) for i, sg in enumerate((1, -1)*5)]; s.key = area("key", (0, 0, 3), (0, 0, 0), .16, 10, AM, .8); s.cam = cam((0, 0, 1), (0, 1, 0), 50, 2.4, 1.0); s.path()
    def hy(s, t): return min(-0.6+V*t, LIFT) if t < T0 else LIFT      # 主角走到流水线哪儿
    def hero(s, t):
        """主角的位置和姿势：在线上走，到头被夹起来放倒、落进木箱"""
        t0 = T0; y = s.hy(t); a = ss(t, t0+.15, t0+.75); b = ss(t, t0+.70, t0+1.65); c = ss(t, t0+1.55, t0+2.25); bx, by, bz = s.box; P = np.array([0, y, 0.0])*(1-b)+np.array([bx, by-.31, 0.0])*b; P[2] = .52*a*(1-c)+(bz-.045)*c; return P, b*math.pi/2
    def path(s):
        F = lambda dt: s.hero(dt)[0]
        K = [   # 秒, 机位相对主角, 看主角哪儿（相对）, 焦距, 侧倾
         (0.0, (.62, -1.15, .10), (.02, .25, .10), 45, -3), (2.2, (.42, -.62, .12), (0, .04, .13), 50, -1), (4.6, (.36, -.30, .34), (0, .02, .36), 55, 2), (7.2, (.40, .22, .56), (0, 0, .46), 50, 3), (9.6, (.37, .46, .40), (0, 0, .34), 48, 0),
         (11.2, (.24, .62, .33), (0, 0, .32), 46, -2), (13.2, (.44, -.12, .30), (0, 0, .30), 52, 0), (15.0, (.52, -.34, .36), (0, 0, .31), 50, 2), (16.4, (.74, -.60, .42), (0, .05, .28), 42, 2), (17.6, (.78, -.42, .40), (0, .22, .16), 38, 1), (18.8, (.44, -.16, .62), (0, .28, .03), 34, -2), (19.7, (.15, .44, .27), (0, .17, .04), 30, 0), (DUR, (.03, .60, .080), (0, .16, .045), 28, 0)]
        T_ = np.array([k[0] for k in K]); s.cp = CubicSpline(T_, np.array([k[1] for k in K]), bc_type="natural"); s.cg = PchipInterpolator(T_, np.array([k[2] for k in K])); s.cl = PchipInterpolator(T_, [k[3] for k in K]); s.cr = PchipInterpolator(T_, [k[4] for k in K])
    def pose(s, t):
        u = min(max(t, 0), DUR); st, pa, pt = s.m
        for o, c, x, y, h in s.sh:
            yy = y-0.6+V*min(t, T0)+(0 if not h else 0); p = (x, yy, 0.0)
            if h: P, r = s.hero(t); o.location = P; o.rotation_euler = (-r, 0, math.radians(-90)); c.location = (x, s.hy(t), 0)
            else: o.location = p; c.location = p
            w = o.location.y if not h else s.hy(t); m = st if w < BOOTH else pa if w < STAMP else pt; (setattr(o.material_slots[0], "material", m) if o.material_slots[0].material != m else None); o.hide_render = c.hide_render = (yy > 13.5 or yy < -6.5) or (not h and x == 0 and yy > LIFT+.05)
        for r in s.rl: r.rotation_euler = (V*min(t, T0)/.030, math.pi/2, 0)
        k = abs(((V*min(t, T0)-.6-STAMP)/.36+.5) % 1-.5)*2; q = math.exp(-(k/.22)**2); s.st[0].location.x = -.155-.16*(1-q)
        P, r = s.hero(t); t0 = T0; g = ss(t, t0-.55, t0-.05); cl = ss(t, t0-.10, t0+.10); rel = ss(t, t0+2.22, t0+2.42); aw = 1.5*ss(t, t0+2.28, t0+2.75); z = P[2]+.36+1.2*(1-g)+1.3*rel
        for sg, c in zip((-1, 1), s.g): c.location = (P[0]-aw+sg*(.092+.05*(1-cl)+.05*rel), P[1]+math.sin(r)*.30, P[2]+(.30 if r < .01 else .30*math.cos(r))+1.2*(1-g)+1.3*rel)
        s.gb.location = (P[0]-aw, P[1]+math.sin(r)*.30, s.g[0].location.z+.13); s.gr.location = (P[0]-aw, P[1]+math.sin(r)*.30, s.g[0].location.z+.15)
        bx, by, bz = s.box; k = ss(t, DUR-1.05, DUR-.10)**1.3; a = math.radians(112)*(1-k); s.lid.location = (bx+.45-.45*math.cos(a), by, bz+.17+.45*math.sin(a)); s.lid.rotation_euler = (0, a, 0)
        H, _ = s.hero(u); c = s.cp(u); g_ = s.cg(u); j = np.array([wob(t*4, 1), wob(t*4, 2), wob(t*4, 3)])*.0014+np.array([wob(t, 4, .5), wob(t, 5, .5), wob(t, 6, .5)])*.007; H2 = np.array([H[0], H[1], H[2]*.85]); e = H2+c+j; at = H2+g_; s.cam.location = e; s.cam.rotation_quaternion = (Vector(e)-Vector(at)).to_track_quat("Z", "Y") @ Quaternion((0, 0, 1), math.radians(float(s.cr(u)))); s.cam.data.lens = float(s.cl(u)); s.cam.data.dof.focus_distance = max(.12, float(np.linalg.norm(e-at))-.06); L = at+np.array([-.75, .55, .75]); s.key.location = L; s.key.rotation_euler = Vector(L-at).to_track_quat("Z", "Y").to_euler(); s.key.data.energy = 7*ss(t, .3, 2.0)*(1-.9*ss(t, DUR-.8, DUR-.12))
def build(w, spp): sc = reset(w, int(round(w*0.41875/2))*2, spp, 3, 0.025); world((0.0016, 0.0020, 0.0032), 1.0); return sc, Line()
if __name__ == "__main__":
    if sys.argv[1] == "test":
        import cv2; sc, s = build(480, 8); im = []
        for a in sys.argv[3:]: s.pose(float(a)); p = f"{S_}/test/ln.exr"; shoot(sc, p); q = (aces(rexr(p)["C"])[..., ::-1]**(1/2.2)*255).astype(np.uint8).copy(); cv2.putText(q, a, (6, 18), 0, .5, (255, 255, 255), 1, cv2.LINE_AA); im.append(q)
        while len(im) % 3: im.append(np.zeros_like(im[0]))
        cv2.imwrite(sys.argv[2], np.vstack([np.hstack(im[i:i+3]) for i in range(0, len(im), 3)]), [1, 92])
    else:
        d = f"{S_}/take/a"; os.makedirs(d, exist_ok=True); sc, s = build(1536, 8); FL = eval(sys.argv[2]) if len(sys.argv) > 2 else [i for i in range(N) if i % 2 == 0 or i >= int(16.6*24) or i == N-1]
        mv = [x for q in s.sh for x in q[:2]]+s.rl+s.st+s.g+[s.gb, s.gr, s.lid, s.cam, s.key]; near = lambda o, y0: abs(o.matrix_world.translation.y-y0) < 5
        for i in FL:
            p = f"{d}/{i:04d}.exr"
            if os.path.exists(p): continue
            t = i/24; tt = time.time()
            for o in mv: o.animation_data_clear()
            y0 = s.hy(t); act = [o for o in mv if o in (s.cam, s.key, s.lid, s.gb, s.gr) or o in s.g or o in s.st or abs(o.location.y-y0) < 6]
            for f, u in ((9.75, t-.5/48), (10.25, t+.5/48)):
                s.pose(u)
                for o in act: o.keyframe_insert("location", frame=f); o.keyframe_insert("rotation_quaternion" if o.rotation_mode == "QUATERNION" else "rotation_euler", frame=f)
            s.pose(t); sc.render.use_motion_blur = True; sc.render.motion_blur_shutter = .5; sc.frame_set(10); sc.cycles.seed = i; sc.render.filepath = p+".tmp.exr"; r = sc.render.image_settings; r.file_format = "OPEN_EXR"; r.color_depth = "16"; t1 = time.time(); bpy.ops.render.render(write_still=True); os.replace(p+".tmp.exr", p); print("渲 a", i, N, "摆", round(t1-tt, 1), "渲", round(time.time()-t1, 1), flush=True)
