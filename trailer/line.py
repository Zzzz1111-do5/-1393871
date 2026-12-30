"""一镜到底 · 第一段：流水线。成排弹体滑过来，镜头跟住一枚：裸钢 → 过漆房 → 压红圈 → 吊进木箱 → 合盖全黑。31 拍。
外形是最普通的炮弹样子，只当道具看。  python line.py test 输出.jpg 秒…    python line.py r [帧表达式]"""
import sys; from look import *; from pic import hall; from mats import *; import bmesh; from mathutils import Quaternion; from scipy.interpolate import PchipInterpolator, CubicSpline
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
BOOTH, STAMP, LIFT = 6.4, 8.2, 9.7      # 漆房、压圈、吊装在流水线上的位置（米）
T0 = (LIFT+0.6)/V      # 主角到头、流水线停下
FUR = -1.45      # 炉口
LANES = (0.0, -.56, -1.12, -1.68, -2.24, -2.80); SP = .38      # 主角在最靠外的一条，镜头那边空着，整枚都看得见
def shellmat():
    """一种材质从头管到尾，按走到流水线哪儿变：炉口出来烧得通红 → 冷成钢 → 过漆房喷成深绿 → 压上一道红圈"""
    m = bpy.data.materials.new("shell"); T, b, out = fresh(m); O = T.n("ShaderNodeTexCoord").outputs["Object"]; P = T.sep(O); y = T.sep(T.n("ShaderNodeNewGeometry").outputs["Position"])[1]; D = lambda k: T.sep(box(T, load(DT+"/rgb.png", "Non-Color"), T.vm("SCALE", O, scale=k)).outputs["Color"]); d1, d2 = D(4.0), D(.84); sm = box(T, load(DT+"/s.png", "Non-Color"), T.vm("SCALE", O, scale=2.2)).outputs["Color"]
    cool = T.add(y, T.add(T.mul(T.ss(P[2], .30, .60), .75), T.mul(T.add(d2[2], -.5), 1.3))); hot = T.m("SUBTRACT", 1.0, T.ss(cool, -1.1, 3.5)); pt = T.ss(T.add(y, T.add(T.mul(T.add(d2[2], -.5), .16), T.mul(T.add(d1[2], -.5), .05))), BOOTH-.05, BOOTH+.09); bd = T.mul(T.mul(T.ss(P[2], .3835, .3850), T.m("SUBTRACT", 1.0, T.ss(P[2], .3965, .3980))), T.ss(y, STAMP-.03, STAMP+.03))
    g = T.m("MULTIPLY_ADD", d2[2], .30, .80); w = T.mul(d1[1], T.m("SUBTRACT", .8, T.mul(pt, .45))); st = T.mix(T.ss(hot, .02, .30), T.vm("SCALE", (.46, .45, .44), scale=g), (.060, .050, .045)); c = T.mix(pt, st, T.vm("SCALE", (.040, .052, .030), scale=g)); c = T.mix(bd, c, (.42, .035, .02)); c = T.mix(T.mul(w, T.m("SUBTRACT", 1.0, T.ss(hot, 0, .3))), c, (.50, .49, .47)); T.L(c, b.inputs["Base Color"])
    r = T.add(T.add(.24, T.add(T.mul(pt, .16), T.mul(T.ss(hot, .02, .4), .34))), T.mul(T.add(sm, -.5), .36)); T.L(T.m("MAXIMUM", T.m("MINIMUM", r, .95), .08), b.inputs["Roughness"]); T.L(T.m("MAXIMUM", T.m("SUBTRACT", 1.0, T.m("MAXIMUM", pt, T.ss(hot, .05, .4))), T.mul(w, .8)), b.inputs["Metallic"]); T.L(T.mul(pt, .3), b.inputs["Coat Weight"]); b.inputs["Coat Roughness"].default_value = .08
    pc = T.m("SUBTRACT", 1.0, T.mul(T.ss(T.add(T.mul(d2[2], .62), T.mul(d1[2], .38)), .40, .72), .80)); e = T.mix(T.ss(hot, .25, .95), (.75, .035, .004), (1.0, .36, .075)); k = T.mul(T.mul(T.m("POWER", hot, 2.6), pc), 10.5); T.L(e, b.inputs["Emission Color"]); T.L(k, b.inputs["Emission Strength"])
    bp = T.n("ShaderNodeBump"); bp.inputs["Strength"].default_value = .24; bp.inputs["Distance"].default_value = .001; T.L(T.add(d1[0], T.mul(d2[0], .6)), bp.inputs["Height"]); T.L(bp.outputs[0], b.inputs["Normal"]); m.cycles.emission_sampling = "NONE"; return m
def glow(name, col, k): m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear(); e = nt.nodes.new("ShaderNodeEmission"); e.inputs[0].default_value = (*col, 1); e.inputs[1].default_value = k; nt.links.new(e.outputs[0], nt.nodes.new("ShaderNodeOutputMaterial").inputs[0]); return m
class Line:
    def __init__(s):
        st = mat("steel", (0.46, 0.45, 0.44), 0.24, 1.0, wear=.8); dk = mat("dark", (0.07, 0.07, 0.072), 0.42, 0.7, wear=.5); sm_ = shellmat(); me = turn("sh", PR); me.materials.append(sm_); s.sh = []; r = np.random.RandomState(2)
        s.cup = turn("cup", [(-.030, 0), (-.030, .098), (-.024, .102), (.012, .102), (.018, .096), (.018, .078), (.004, .076)], 64); s.cup.materials.append(dk)
        for ln, x in enumerate(LANES):
            for i in range(-18, 48): o = ob("s", me); o.rotation_euler = (0, 0, r.uniform(0, 6.28) if (ln, i) != (0, 0) else 0); c = ob("c", s.cup); s.sh.append((o, c, x, i*SP+(SP/2 if ln % 2 else 0), (ln, i) == (0, 0)))
        rl = turn("roll", [(-.16, 0), (-.16, .026), (-.155, .030), (.155, .030), (.16, .026), (.16, 0)], 24); rl.materials.append(st); s.rl = []
        for x in LANES:
            for i in range(150 if x else 124): s.rl.append(ob("r", rl, None, (x, -4.2+i*0.115, -.062), (0, math.pi/2, 0)))
            for sg in (-1, 1): ob("rail", cube("rail", (.028, 18 if x else 14.5, .070)), dk, (x+sg*.185, 4.5 if x else 2.75, -.060))
            for i in range(60 if x else 46):
                for sg in (-1, 1): ob("bolt", (s.__dict__.setdefault("bm", turn("bolt", [(0, 0), (0, .009), (.006, .009), (.008, .006), (.008, 0)], 6, 20))), st, (x+sg*.200, -4+i*.30, -.060), (0, sg*math.pi/2, 0))
            for i in range(9 if x else 7): ob("leg", cube("leg", (.30, .07, .80)), dk, (x, -3.6+i*2.0, -.50))
        ob("floor", cube("floor", (16, 34, .05)), dk, (0, 5, -.95))
        # ---- 炉子：一堵厚墙，每条线一个炉口，里头亮得发白
        fx, wx = LANES[-1], LANES[0]; cx = (fx+wx)/2; W_ = wx-fx+.95; fw = mat("furn", (.055, .050, .048), .62, .55, wear=.4); ob("ft", cube("ft", (W_, .55, 1.25), .02), fw, (cx, FUR, .80+.625)); ob("fb", cube("fb", (W_, .55, .86), .02), fw, (cx, FUR, -.10-.43))
        for i in range(len(LANES)+1): x = wx+.28-i*.56; ob("fp", cube("fp", (.13 if 0 < i < len(LANES) else .40, .55, .92), .012), fw, (x+(.13 if i == 0 else -.13 if i == len(LANES) else 0), FUR, .35))
        ob("fg", cube("fg", (W_-.3, .02, 1.0)), glow("fire", (1.0, .34, .07), 24), (cx, FUR-1.15, .35)); ob("fg2", cube("fg2", (W_-.3, 1.0, .02)), glow("fire2", (1.0, .30, .055), 13), (cx, FUR-.75, .84))
        ob("fr", cube("fr", (2.6, .50, 2.6), .02), fw, (wx+.475+1.3, FUR-.05, .40)); [ob("frr", cube("frr", (.07, .08, 2.4), .006), dk, (wx+.62+i*.42, FUR+.24, .45)) for i in range(6)]; ob("slot", cube("slot", (.62, .02, .035)), glow("slotg", (1.0, .32, .06), 20), (wx+1.38, FUR+.215, .62)); [ob("frp", turn("frp", [(-1.3, 0), (-1.3, .045), (1.3, .045), (1.3, 0)], 24), st, (wx+1.8, FUR+.30, z), (0, math.pi/2, 0)) for z in (.05, .18, 1.30)]; [ob("gau", turn("gau", [(0, 0), (0, .055), (.03, .055), (.03, .045), (.026, 0)], 28), st, (wx+1.05+i*.30, FUR+.21, .92), (-math.pi/2, 0, 0)) for i in range(3)]
        for i in range(14): ob("rib", cube("rib", (.05, .10, 1.15), .006), dk, (fx-.4+i*(W_-.1)/13, FUR+.30, 1.42))
        [ob("pipe", turn("pipe", [(-W_/2, 0), (-W_/2, .055), (W_/2, .055), (W_/2, 0)], 24), st, (cx, FUR+.42, z), (0, math.pi/2, 0)) for z in (.98, 1.16)]
        for i, (y, e) in enumerate(((FUR+.30, 60), (-.55, 34), (.35, 18), (1.3, 8))): area("hot", (cx, y, .92), (cx, y+.1, 0), .5, e, (1.0, .30, .07), W_-.6); area("hot2", (.42, y, .10), (-.4, y, .25), .25, e*.10, (1.0, .30, .07), .6)
        # ---- 漆房：靠镜头这边敞着，看得见弹体从喷头前面过去、一点点变绿；压圈的红滚子；吊臂；木箱
        ob("bt", cube("bt", (3.9, .86, .09), .01), dk, (cx, BOOTH, .98)); ob("bb", cube("bb", (.05, .86, 1.2)), dk, (fx-.42, BOOTH, .45)); [ob("bl", cube("bl", (.06, .06, 1.95), .006), dk, (.34, BOOTH+sg*.40, .02)) for sg in (-1, 1)]; [ob("fl", cube("fl", (3.9, .015, .16)), dk, (cx, BOOTH+sg*.42, .90)) for sg in (-1, 1)]
        ob("tube", cube("tube", (3.5, .035, .02)), glow("tube", (.80, .92, 1.0), 16), (cx, BOOTH-.22, .925)); area("bk", (cx, BOOTH, .90), (cx, BOOTH, 0), .30, 46, (.80, .92, 1.0), 3.4); area("bk2", (.30, BOOTH-.30, .86), (0, BOOTH, .3), .06, 7, (.80, .92, 1.0), .3)
        ms = bpy.data.materials.new("mist"); T, _, out = fresh(ms); O = T.sep(T.n("ShaderNodeTexCoord").outputs["Object"]); nz = T.n("ShaderNodeTexNoise"); nz.noise_dimensions = "4D"; T.L(T.comb(T.mul(O[0], 1), T.mul(O[1], 7), T.mul(O[2], 7)), nz.inputs["Vector"]); nz.inputs["Scale"].default_value = 1.0; nz.inputs["Detail"].default_value = 5; s.nw = nz.inputs["W"]; rr = T.add(T.m("POWER", T.mul(O[1], 1/.21), 2.0), T.m("POWER", T.mul(O[2], 1/.34), 2.0)); al = T.mul(T.mul(T.m("SUBTRACT", 1.0, T.ss(rr, .05, 1.0)), T.ss(nz.outputs[0], .34, .72)), .42); e = T.n("ShaderNodeEmission"); e.inputs[0].default_value = (.50, .60, .54, 1); e.inputs[1].default_value = .34; tr_ = T.n("ShaderNodeBsdfTransparent"); mx = T.n("ShaderNodeMixShader"); T.L(al, mx.inputs[0]); T.L(tr_.outputs[0], mx.inputs[1]); T.L(e.outputs[0], mx.inputs[2]); T.L(mx.outputs[0], out.inputs[0]); ms.cycles.emission_sampling = "NONE"
        for x in LANES:
            for dx, dy in ((.09, .02), (-.11, -.03)): me_ = bpy.data.meshes.new("mc"); me_.from_pydata([(0, -.22, -.36), (0, .22, -.36), (0, .22, .36), (0, -.22, .36)], [], [(0, 1, 2, 3)]); me_.materials.append(ms); q = bpy.data.objects.new("mc", me_); q.location = (x+dx, BOOTH+dy, .33); bpy.context.scene.collection.objects.link(q); q.visible_shadow = False
        for x in LANES:
            for z in (.12, .30, .47): ob("noz", turn("noz", [(0, 0), (0, .016), (.05, .016), (.062, .007), (.075, .007), (.075, 0)], 20), st, (x-.24, BOOTH+.02, z), (0, math.pi/2, 0))
            ob("np", cube("np", (.022, .022, .95)), dk, (x-.25, BOOTH+.02, .42))
        red = mat("redp", (.42, .030, .018), .35, 0.0, wear=.2, coat=.5); s.st = []; s.whl = [ob("whl", turn("whl", [(-.0065, 0), (-.0065, .050), (-.004, .056), (.004, .056), (.0065, .050), (.0065, 0)], 48), red, (x-.137, STAMP, .3905)) for x in LANES]; [ob("wa", cube("wa", (.05, .05, 1.0), .006), dk, (x-.26, STAMP, .42)) for x in LANES]; [ob("wb", cube("wb", (.15, .030, .030), .004), st, (x-.19, STAMP, .425)) for x in LANES]
        s.g = [ob("claw", cube("claw", (.030, .075, .20), .006), st, (0, 0, 9)) for _ in (0, 1)]; s.gb = ob("gb", cube("gb", (.26, .10, .07), .008), dk, (0, 0, 9)); s.gr = ob("rod", turn("rod", [(0, 0), (0, .020), (2.2, .020), (2.2, 0)], 32), st, (0, 0, 9))
        wd = wood("wood"); bx, by, bz = s.box = (0.22, LIFT+1.25, -.42); [ob("wb", cube("wb", z), wd, (bx+p[0], by+p[1], bz+p[2])) for z, p in (((.86, 1.0, .03), (0, 0, -.14)), ((.03, 1.0, .30), (-.43, 0, 0)), ((.03, 1.0, .30), (.43, 0, 0)), ((.86, .03, .30), (0, -.5, 0)), ((.86, .03, .30), (0, .5, 0)))]; ob("tbl", cube("tbl", (1.0, 1.15, .06)), dk, (bx, by, bz-.19)); ob("tl", cube("tl", (.5, .5, .36)), dk, (bx, by, bz-.38))
        for x in (-.28, .28): ob("in", me, None, (bx+x, by-.31, bz-.045), (-math.pi/2, 0, 0))
        [ob("sep", cube("sep", (.025, .96, .16)), wd, (bx+x, by, bz-.05)) for x in (-.14, .14)]; [ob("cr", cube("cr", (.80, .05, .09)), wd, (bx, by+y, bz-.10)) for y in (-.25, .22)]
        for i in range(5): ob("stk", cube("stk", (.90, 1.06, .36)), wd, (1.35+(i % 2)*.03, LIFT+2.9+(i//2)*1.15, -.74+(i % 2)*.38))      # 旁边码着钉好的箱子
        s.lid = ob("lid", cube("lid", (.90, 1.04, .035)), wd); [ob("lb", cube("lb", (.90, .09, .025)), wd, (0, y, .028)).__setattr__("parent", s.lid) for y in (-.32, .32)]
        # ---- 一排高窗：外面透进来冷光，弹体的轮廓靠它托出来
        wn = bpy.data.materials.new("win"); T, _, out = fresh(wn); P_ = T.n("ShaderNodeNewGeometry").outputs["Position"]; n1 = T.noise(P_, 1.1, 4, .6); n2 = T.noise(P_, 9.0, 5, .65); zz = T.sep(P_)[2]; e = T.n("ShaderNodeEmission"); T.L(T.mix(n1, (.30, .46, .70), (.58, .70, .86)), e.inputs[0]); T.L(T.mul(T.mul(T.ss(n2, .25, .70, .25, 1.0), T.ss(zz, .3, 2.6, .35, 1.0)), .72), e.inputs[1]); T.L(e.outputs[0], out.inputs[0]); wn.cycles.emission_sampling = "NONE"
        for i in range(10):
            y = -3.0+i*2.1; ob("win", cube("win", (.02, 1.30, 2.30)), wn, (-4.45, y, 1.65)); [ob("mu", cube("mu", (.05, .035, 2.34), .004), dk, (-4.40, y-.65+j*.325, 1.65)) for j in range(5)]; [ob("mh", cube("mh", (.05, 1.34, .035), .004), dk, (-4.40, y, .52+j*.452)) for j in range(6)]
        ob("wall", cube("wall", (.10, 26, 6.0)), dk, (-4.62, 6, 1.6)); ob("dado", cube("dado", (.14, 26, 1.45)), dk, (-4.40, 6, -.22))
        # ---- 厂房：立柱、桁架、一排排高处的灯，往深处退
        for i in range(12): [ob("col", cube("col", (.20, .20, 5.2)), dk, (x, -4+i*1.9, 1.6)) for x in (-3.9, 3.4)]
        for i in range(12): ob("beam", cube("beam", (8.2, .12, .20)), dk, (-.35, -4+i*1.9, 3.2)); ob("beam2", cube("beam2", (8.2, .07, .07)), dk, (-.35, -4+i*1.9, 3.75))
        for i in range(11):
            for x in (-2.6, .9): ob("lampb", cube("lampb", (.34, .34, .10), .02), dk, (x, -3.0+i*1.9, 2.75)); ob("lamp", cube("lamp", (.28, .28, .012)), glow("lampg", (1.0, .80, .55) if i % 3 else (.72, .86, 1.0), 30), (x, -3.0+i*1.9, 2.69))
        for i in range(46): ob("led", turn("led", [(0, 0), (0, .012), (.01, .008), (.012, 0)], 10), glow("led", ((1.0, .5, .16), (.55, .75, 1.0), (1.0, .16, .06))[r.choice(3, p=[.55, .33, .12])], r.uniform(8, 40)), (-r.uniform(3.3, 4.0), r.uniform(-1, 17), r.uniform(-.2, 2.6)))
        s.lt = [area("slit", (sg*1.35-.4, .6+i*1.75, 1.95), (-.4, .6+i*1.75+.3, .25), 0.12, 44, AM if i % 2 else BL, 1.1) for i, sg in enumerate((1, -1)*5)]; s.key = area("key", (0, 0, 3), (0, 0, 0), .16, 10, AM, .8); s.rim = area("rim", (0, 0, 3), (0, 0, 0), .10, 10, BL, .9); s.cam = cam((0, 0, 1), (0, 1, 0), 50, 2.8, 1.0); s.path()
    def hy(s, t): return min(-0.6+V*t, LIFT) if t < T0 else LIFT      # 主角走到流水线哪儿
    def hero(s, t):
        """主角的位置和姿势：在线上走，到头被夹起来放倒、落进木箱"""
        t0 = T0; y = s.hy(t); a = ss(t, t0+.15, t0+.75); b = ss(t, t0+.70, t0+1.65); c = ss(t, t0+1.55, t0+2.25); bx, by, bz = s.box; P = np.array([0, y, 0.0])*(1-b)+np.array([bx, by-.31, 0.0])*b; P[2] = .52*a*(1-c)+(bz-.045)*c; return P, b*math.pi/2
    def path(s):
        F = lambda dt: s.hero(dt)[0]
        K = [   # 秒, 机位相对主角, 看主角哪儿（相对）, 焦距, 侧倾
         (0.0, (1.18, 2.50, .52), (-.72, -.50, .30), 30, -2), (2.4, (1.22, 1.85, .46), (-.24, -.10, .30), 32, -1), (4.8, (1.42, .62, .40), (0, .02, .31), 31, 0), (7.0, (.92, -.02, .54), (0, 0, .47), 42, 1), (8.8, (.98, .16, .50), (0, .02, .46), 42, 0),
         (10.5, (1.55, .20, .43), (0, .16, .31), 31, 0), (12.4, (1.50, -.06, .42), (0, .0, .31), 31, 0), (14.1, (1.34, -.62, .48), (-.02, .02, .325), 31, 1), (15.6, (1.42, -1.35, .58), (-.22, .35, .30), 30, 0), (16.9, (1.40, -1.10, .62), (-.02, .18, .33), 31, 0), (18.1, (1.18, -.40, .82), (0, .24, .10), 32, -1), (19.0, (.64, .02, .66), (0, .30, .04), 32, -1), (19.8, (.17, .44, .30), (0, .17, .04), 30, 0), (DUR, (.03, .60, .080), (0, .16, .045), 28, 0)]
        T_ = np.array([k[0] for k in K]); s.cp = CubicSpline(T_, np.array([k[1] for k in K]), bc_type="natural"); s.cg = PchipInterpolator(T_, np.array([k[2] for k in K])); s.cl = PchipInterpolator(T_, [k[3] for k in K]); s.cr = PchipInterpolator(T_, [k[4] for k in K])
    def pose(s, t):
        u = min(max(t, 0), DUR)
        for o, c, x, y, h in s.sh:
            yy = y-.6+V*min(t, T0)
            if h: P, r = s.hero(t); o.location = P; o.rotation_euler = (-r, 0, 0); c.location = (x, s.hy(t), 0)
            else: o.location = c.location = (x, yy, 0.0)
            o.hide_render = c.hide_render = (yy > 14.5 or yy < FUR-.9) or (not h and x == 0 and yy > LIFT+.05)
        s.nw.default_value = t*1.7
        for w in s.whl: w.rotation_euler = (0, 0, -V*min(t, T0)/.056)
        for r in s.rl: r.rotation_euler = (V*min(t, T0)/.030, math.pi/2, 0)
        P, r = s.hero(t); t0 = T0; g = ss(t, t0-.55, t0-.05); cl = ss(t, t0-.10, t0+.10); rel = ss(t, t0+2.22, t0+2.42); aw = 1.5*ss(t, t0+2.28, t0+2.75); z = P[2]+.36+1.2*(1-g)+1.3*rel
        for sg, c in zip((-1, 1), s.g): c.location = (P[0]-aw+sg*(.092+.05*(1-cl)+.05*rel), P[1]+math.sin(r)*.30, P[2]+(.30 if r < .01 else .30*math.cos(r))+1.2*(1-g)+1.3*rel)
        s.gb.location = (P[0]-aw, P[1]+math.sin(r)*.30, s.g[0].location.z+.13); s.gr.location = (P[0]-aw, P[1]+math.sin(r)*.30, s.g[0].location.z+.15)
        bx, by, bz = s.box; k = ss(t, DUR-1.05, DUR-.10)**1.3; a = math.radians(95)*(1-k); s.lid.location = (bx-.45+.45*math.cos(a), by, bz+.17+.45*math.sin(a)); s.lid.rotation_euler = (0, -a, 0)      # 盖子在对面，不挡镜头
        H, _ = s.hero(u); c = s.cp(u); g_ = s.cg(u); j = np.array([wob(t*4, 1), wob(t*4, 2), wob(t*4, 3)])*.0014+np.array([wob(t, 4, .5), wob(t, 5, .5), wob(t, 6, .5)])*.007; H2 = np.array([H[0], H[1], H[2]*.85]); e = H2+c+j; at = H2+g_; s.cam.location = e; s.cam.rotation_quaternion = (Vector(e)-Vector(at)).to_track_quat("Z", "Y") @ Quaternion((0, 0, 1), math.radians(float(s.cr(u)))); s.cam.data.lens = float(s.cl(u)); s.cam.data.dof.focus_distance = max(.12, float(np.linalg.norm(e-at))-.06); L = at+np.array([-.75, .55, .75]); s.key.location = L; s.key.rotation_euler = Vector(L-at).to_track_quat("Z", "Y").to_euler(); s.key.data.energy = 9*ss(t, 2.0, 5.0)*(1-.9*ss(t, DUR-.8, DUR-.12)); L = at+np.array([-.55, -.95, .55]); s.rim.location = L; s.rim.rotation_euler = Vector(L-at).to_track_quat("Z", "Y").to_euler(); s.rim.data.energy = 8*ss(t, 3.0, 5.5)*(1-.9*ss(t, DUR-.8, DUR-.12))
def shoot2(sc, p):
    r = sc.render.image_settings
    try: r.media_type = "MULTI_LAYER_IMAGE"
    except Exception: pass
    r.file_format = "OPEN_EXR_MULTILAYER"; r.color_depth = "16"; sc.render.filepath = p+".part.exr"; t = time.time(); bpy.ops.render.render(write_still=True); os.replace(p+".part.exr", p); print("渲", os.path.basename(p), round(time.time()-t, 1), "秒", flush=True)
def build(w, spp): sc = reset(w, int(round(w*0.41875/2))*2, spp, 3, 0.025); world((0.0030, 0.0036, 0.0052), 1.0); vl = sc.view_layers[0]; vl.use_pass_mist = True; ms = sc.world.mist_settings; ms.start = 1.0; ms.depth = 19.0; ms.falloff = "LINEAR"; return sc, Line()
if __name__ == "__main__":
    if sys.argv[1] == "test":
        import cv2; sc, s = build(480, 8); im = []
        for a in sys.argv[3:]: s.pose(float(a)); p = f"{S_}/test/ln.exr"; shoot2(sc, p); E = rexr(p); q = (aces(hall(E["C"], next(v for k, v in E.items() if "Mist" in k).squeeze(), s.hy(float(a))))[..., ::-1]**(1/2.2)*255).astype(np.uint8).copy(); cv2.putText(q, a, (6, 18), 0, .5, (255, 255, 255), 1, cv2.LINE_AA); im.append(q)
        while len(im) % 3: im.append(np.zeros_like(im[0]))
        cv2.imwrite(sys.argv[2], np.vstack([np.hstack(im[i:i+3]) for i in range(0, len(im), 3)]), [1, 92])
    else:
        A_ = dict(q.split("=") for q in sys.argv[2:] if "=" in q and q[0] != "["); W_ = int(A_.get("w", 1536)); st_ = int(A_.get("step", 2)); d = f"{S_}/take/{A_.get('out', 'a')}"; os.makedirs(d, exist_ok=True); sc, s = build(W_, int(A_.get("spp", 8))); FL = next((eval(q) for q in sys.argv[2:] if q[0] == "["), None) or [i for i in range(N) if i % st_ == 0 or (i >= int(16.6*24) and i % max(1, st_//2) == 0) or i == N-1]
        mv = [x for q in s.sh for x in q[:2]]+s.rl+s.whl+s.g+[s.gb, s.gr, s.lid, s.cam, s.key, s.rim]; near = lambda o, y0: abs(o.matrix_world.translation.y-y0) < 5
        for i in FL:
            p = f"{d}/{i:04d}.exr"
            if os.path.exists(p): continue
            t = i/24; tt = time.time()
            for o in mv: o.animation_data_clear()
            y0 = s.hy(t); act = [o for o in mv if o in (s.cam, s.key, s.rim, s.lid, s.gb, s.gr) or o in s.g or o in s.whl or abs(o.location.y-y0) < 6]
            for f, u in ((9.75, t-.5/48), (10.25, t+.5/48)):
                s.pose(u)
                for o in act: o.keyframe_insert("location", frame=f); o.keyframe_insert("rotation_quaternion" if o.rotation_mode == "QUATERNION" else "rotation_euler", frame=f)
            s.pose(t); sc.render.use_motion_blur = True; sc.render.motion_blur_shutter = .5; sc.frame_set(10); sc.cycles.seed = i; t1 = time.time(); shoot2(sc, p); print("渲 a", i, N, "摆", round(t1-tt, 1), "渲", round(time.time()-t1, 1), flush=True)
