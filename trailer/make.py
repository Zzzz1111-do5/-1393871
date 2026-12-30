"""一镜到底 · 第一段：跟着一块钢料走，看它一道工序一道工序变成一枚炮弹。47 拍。
炉口 → 锻压三锤 → 水雾冷却 → 车削 → 套铜环 → 旋弹尖 → 喷漆 → 红圈 → 抱爪、翻平、落进绒托、扣锁 → 合盖全黑。只做外壳和零件的样子，当电影道具看，没有真实尺寸和内部。
python make.py test 输出.jpg 拍…（从 0 起）    python make.py r w=1536 spp=8 step=2 out=a"""
import sys; A_ = sys.argv[:]; sys.argv = ["x"]; from line import *; sys.argv = A_
from pic import hall
DUR = 47*BT; N = int(round(DUR*24)); PI = .95; bt = lambda b: b*BT      # PI：相邻两个工位隔多远（米）
Y0 = 0.0; X_L = (0.0, -1.9, -3.8)      # 三条线，主角在最外边一条
# ---------------------------------------------------------------- 时间：第几拍走到第几个工位
IDX = PchipInterpolator([bt(b) for b in (-4, 0, 3.0, 4.3, 7.9, 8.9, 11.4, 12.4, 17.4, 18.4, 21.4, 22.4, 25.3, 26.6, 28.0, 29.0, 31.0, 32.0, 60)], [-1.45, -.80, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8])
def pos(t): return float(IDX(t))      # 主角在第几个工位（带小数：正在路上）
HIT = [bt(b) for b in (5, 6, 7)]      # 三锤落下
def prog(t, a, b): return min(max((t-bt(a))/(bt(b)-bt(a)), 0), 1)
# ---------------------------------------------------------------- 弹体外形：四种，按工序过渡（高, 半径）
NZ = 64; ZS = np.concatenate([[0, .004], np.linspace(.010, .496, NZ-6), [.4985, .500, .5002, .5002]])
def prof(kind):
    z = ZS; h = {"b": .30, "1": .36, "2": .44, "3": .50}.get(kind, .50); u = z/.5002*h; k = z/.5002
    if kind == "b": r = .068*np.ones_like(z); e = np.minimum(z, .5002-z); r = r-.012*np.exp(-(e/.010)**1.2)
    elif kind == "1": r = .081-.010*k**2-.020*np.clip((k-.72)/.28, 0, 1)**2+.0025*np.sin(k*17)
    elif kind == "2": r = .078-.034*np.clip((k-.55)/.45, 0, 1)**1.7+.0016*np.sin(k*21+1)
    elif kind == "3": r = np.interp(z, [p[0] for p in PB], [p[1] for p in PB])+.0032
    else: r = np.interp(z, [p[0] for p in PB], [p[1] for p in PB])
    e = z; r = r-(.006 if kind != "f" else 0)*np.exp(-(e/.006)); r = r.copy(); r[0] = 0; r[-1] = 0; r[-2] = min(r[-2], .0300) if kind in "3f" else r[-2]*.9; return np.stack([u, r], 1)
PB = [(0, .058), (.006, .067), (.030, .0705), (.044, .0705), (.0455, .0668), (.0665, .0668), (.068, .0722), (.300, .0725), (.360, .0720), (.420, .0670), (.470, .0585), (.4985, .0520), (.4995, .0300), (.5002, .0300)]
PC = [(.4995, 0), (.4995, .0300), (.5000, .0513), (.5030, .0518), (.5080, .0508), (.5095, .0490), (.5110, .0490), (.530, .0420), (.565, .0290), (.580, .0235), (.582, .0200), (.606, .0170), (.614, .0110), (.616, 0)]      # 弹尖：单独一个零件，一圈防滑纹
def lathe_mesh(name, n=112):
    A = np.linspace(0, 2*math.pi, n, endpoint=False); m = len(ZS); me = bpy.data.meshes.new(name); f = [(i*n+j, i*n+(j+1) % n, (i+1)*n+(j+1) % n, (i+1)*n+j) for i in range(m-1) for j in range(n)]; me.from_pydata([(0, 0, 0)]*(m*n), [], f); me.polygons.foreach_set("use_smooth", np.ones(len(f), bool)); me["ang"] = 1; return me, np.cos(A), np.sin(A)
def shape(me, C, S_n, P):
    co = np.stack([np.outer(P[:, 1], C), np.outer(P[:, 1], S_n), np.repeat(P[:, :1], len(C), 1)], -1); me.vertices.foreach_set("co", co.astype(np.float32).ravel()); me.update()
SHP = {k: prof(k) for k in "b123f"}
# ---------------------------------------------------------------- 材质
def piecemat():
    """弹体一种材质管到底。物体颜色四个通道：红 = 多烫，绿 = 车到多高（米/0.6），蓝 = 有没有喷过漆（按位置再算边界），透明 = 红圈压了几成"""
    m = bpy.data.materials.new("piece"); T, b, out = fresh(m); O = T.n("ShaderNodeTexCoord").outputs["Object"]; P = T.sep(O); y = T.sep(T.n("ShaderNodeNewGeometry").outputs["Position"])[1]; oi = T.n("ShaderNodeObjectInfo"); q = T.sep(oi.outputs["Color"]); al = oi.outputs["Alpha"]; rd = oi.outputs["Random"]; Os = T.vm("ADD", O, T.comb(T.mul(rd, 7.3), T.mul(rd, 3.1), T.mul(rd, 5.7)))      # 每一根的花纹都错开
    D = lambda k: T.sep(box(T, load(DT+"/rgb.png", "Non-Color"), T.vm("SCALE", Os, scale=k)).outputs["Color"]); d1, d2, d3 = D(4.0), D(.84), D(1.9); sm = box(T, load(DT+"/s.png", "Non-Color"), T.vm("SCALE", Os, scale=2.2)).outputs["Color"]
    inv = lambda x: T.m("SUBTRACT", 1.0, x); hot = T.m("MULTIPLY", q[0], T.m("SUBTRACT", 1.12, T.add(T.mul(T.ss(P[2], .22, .60), .22), T.mul(d2[2], .24)))); hot = T.m("MINIMUM", T.m("MAXIMUM", hot, 0.0), 1.0)
    cut = inv(T.ss(T.add(P[2], T.mul(q[1], -.6)), -.0012, .0006)); pt = T.mul(T.ss(T.add(y, T.add(T.mul(T.add(d2[2], -.5), .16), T.mul(T.add(d1[2], -.5), .05))), 6*PI-.40, 6*PI-.24), 1.0); ang = T.m("DIVIDE", T.m("ADD", T.m("ARCTAN2", P[1], P[0]), math.pi), 2*math.pi); bd = T.mul(T.mul(T.ss(P[2], .3835, .3850), inv(T.ss(P[2], .3965, .3980))), T.m("LESS_THAN", ang, al))
    lay = T.m("FRACT", T.mul(P[2], 640.0)); lay = T.m("ABSOLUTE", T.add(lay, -.5)); g = T.m("MULTIPLY_ADD", d2[2], .30, .80)      # 车刀留下的一圈圈细纹
    scale_ = T.mix(T.ss(d2[2], .35, .75), (.045, .040, .038), (.115, .075, .055)); steel = T.vm("SCALE", (.60, .59, .575), scale=T.add(.90, T.mul(lay, .20))); c = T.mix(cut, scale_, steel); c = T.mix(pt, c, T.vm("SCALE", (.040, .052, .030), scale=g)); c = T.mix(bd, c, (.42, .035, .02)); T.L(c, b.inputs["Base Color"])
    met = T.mul(cut, inv(pt)); r = T.add(T.mix(cut, (.62,)*3, (.20,)*3), 0) if False else T.add(T.add(.60, T.mul(cut, -.40)), T.mul(T.mul(pt, cut), .20)); r = T.add(r, T.mul(T.add(sm, -.5), .26)); T.L(T.m("MAXIMUM", T.m("MINIMUM", r, .95), .09), b.inputs["Roughness"]); T.L(T.m("MAXIMUM", met, T.mul(T.mul(d1[1], pt), .5)), b.inputs["Metallic"]); T.L(T.mul(pt, .35), b.inputs["Coat Weight"]); b.inputs["Coat Roughness"].default_value = .06; T.L(T.mul(met, .55), b.inputs["Anisotropic"])
    # 烧红的钢：底下透亮，外面一层氧化皮，裂成一片片，边是脆的；转过去的面、两头先凉下来
    n1 = T.noise(Os, 7.5, 9, .70); n2 = T.noise(Os, 78.0, 6, .66); n3 = T.noise(Os, 2.6, 3, .5); Oz = T.sep(Os); n4 = T.noise(T.comb(T.mul(Oz[0], 34), T.mul(Oz[1], 34), T.mul(Oz[2], 5.5)), 1.0, 5, .6)      # 大片的皮、细碎的斑、一头冷一头热、顺着往下的条痕
    sk = T.m("MAXIMUM", T.mul(T.ss(T.add(n1, T.mul(T.add(n2, -.5), .16)), .535, .580), .85), T.mul(T.ss(n2, .600, .660), .55)); fc = T.n("ShaderNodeLayerWeight"); fc.inputs["Blend"].default_value = .42; rim = T.m("SUBTRACT", 1.0, T.mul(T.m("POWER", fc.outputs["Facing"], 1.7), .58)); ends = T.add(.50, T.mul(T.ss(P[2], -.004, .050), .50))
    tp = T.mul(T.mul(T.mul(T.m("SUBTRACT", 1.0, T.mul(sk, .50)), rim), ends), T.add(T.add(.50, T.mul(n3, .62)), T.mul(T.add(n4, -.5), .42))); hh = T.m("MINIMUM", T.mul(hot, T.add(.36, T.mul(tp, .74))), 1.0)      # 这一点的温度
    e = T.mix(T.ss(hh, .18, .92), (.42, .0060, .0006), (1.0, .165, .014)); T.L(e, b.inputs["Emission Color"]); T.L(T.mul(T.m("POWER", hh, 3.6), 3.3), b.inputs["Emission Strength"])
    bp = T.n("ShaderNodeBump"); bp.inputs["Strength"].default_value = .30; bp.inputs["Distance"].default_value = .0012; T.L(T.add(T.mul(T.add(d1[0], T.mul(d2[0], .9)), T.m("SUBTRACT", 1.0, T.mul(cut, .80))), T.mul(T.mul(lay, met), .55)), bp.inputs["Height"]); b2 = T.n("ShaderNodeBump"); b2.inputs["Strength"].default_value = .7; b2.inputs["Distance"].default_value = .0022; T.L(T.mul(sk, T.ss(hot, .02, .3)), b2.inputs["Height"]); T.L(bp.outputs[0], b2.inputs["Normal"]); T.L(b2.outputs[0], b.inputs["Normal"]); m.cycles.emission_sampling = "NONE"; return m
def neck():
    """弹体口上的螺纹"""
    n = 96; m = 60; co = []; A = np.linspace(0, 2*math.pi, n, endpoint=False)
    for i in range(m): z = .497+.026*i/(m-1); co += [((.0288+.0012*math.cos(2*math.pi*((z-.497)/.0032)-a))*math.cos(a), (.0288+.0012*math.cos(2*math.pi*((z-.497)/.0032)-a))*math.sin(a), z) for a in A]
    f = [(i*n+j, i*n+(j+1) % n, (i+1)*n+(j+1) % n, (i+1)*n+j) for i in range(m-1) for j in range(n)]; co.append((0, 0, .523)); f += [((m-1)*n+j, (m-1)*n+(j+1) % n, len(co)-1) for j in range(n)]; me = bpy.data.meshes.new("neck"); me.from_pydata(co, [], f); me.polygons.foreach_set("use_smooth", np.ones(len(f), bool)); return me
def capmesh(n=128):
    """弹尖：下沿一圈直纹滚花"""
    me = turn("cap", PC, n, 40); return me
RING = [(-.0105, .0668), (-.0105, .0742), (-.0085, .0756), (-.0040, .0756), (-.0030, .0748), (.0030, .0748), (.0040, .0756), (.0085, .0756), (.0105, .0742), (.0105, .0668), (-.0105, .0668)]
def chip(seed, turns=13):
    """铁屑：一卷卷的薄带子"""
    r = np.random.RandomState(seed); n = turns*18; co = []; R = r.uniform(.0095, .0165); p = r.uniform(.0062, .0100)
    for i in range(n): a = i/18*2*math.pi; k = R*(1+.25*math.sin(i*.05+seed)+.15*r.randn()*.3); z = i/18*p; w = .0046*(1-.5*(i/n)**4); [co.append((k*math.cos(a)*(1+q*.10), k*math.sin(a)*(1+q*.10), z+q*w)) for q in (-.5, .5)]
    f = [(2*i, 2*i+1, 2*i+3, 2*i+2) for i in range(n-1)]; me = bpy.data.meshes.new("chip"); me.from_pydata(co, [], f); me.polygons.foreach_set("use_smooth", np.ones(len(f), bool)); return me
def copper(name="copper"):
    """车光的铜环：颜色匀净，绕着圈一道道细刀纹"""
    m = bpy.data.materials.new(name); T, b, out = fresh(m); O = T.n("ShaderNodeTexCoord").outputs["Object"]; P = T.sep(O); n = T.noise(O, 26, 3, .55); f = T.noise(T.comb(T.mul(P[0], 5), T.mul(P[1], 5), T.mul(P[2], 950)), 1.0, 2, .5); T.L(T.mix(n, (.70, .275, .130), (.90, .40, .205)), b.inputs["Base Color"]); b.inputs["Metallic"].default_value = 1.0; T.L(T.add(T.add(.17, T.mul(n, .16)), T.mul(f, .08)), b.inputs["Roughness"]); bp = T.n("ShaderNodeBump"); bp.inputs["Strength"].default_value = .16; bp.inputs["Distance"].default_value = .0005; T.L(f, bp.inputs["Height"]); T.L(bp.outputs[0], b.inputs["Normal"]); return m
def hose(pts, r, m):
    c = bpy.data.curves.new("hose", "CURVE"); c.dimensions = "3D"; c.bevel_depth = r; c.bevel_resolution = 3; c.resolution_u = 10; s = c.splines.new("BEZIER"); s.bezier_points.add(len(pts)-1)
    for b, p in zip(s.bezier_points, pts): b.co = p; b.handle_left_type = b.handle_right_type = "AUTO"
    c.materials.append(m); o = bpy.data.objects.new("hose", c); bpy.context.scene.collection.objects.link(o); return o
def pine(name="pine", tint=((.66, .50, .36), (.86, .68, .50)), grime=.35):
    """松木板：ambientCG Wood096 的扫描（CC0），木纹顺着每块板自己的长边走；锯断的那一头另画年轮；积了点灰和手印"""
    m = bpy.data.materials.new(name); T, b, out = fresh(m); D = S_+"/tex/Wood096/Wood096_4K-JPG_"; tc = T.n("ShaderNodeTexCoord"); uv = T.sep(tc.outputs["UV"]); O = tc.outputs["Object"]; e = T.attr("end").outputs["Fac"]; rd = T.n("ShaderNodeObjectInfo").outputs["Random"]; q = T.comb(T.m("MULTIPLY_ADD", uv[0], 2.0, T.mul(rd, 7.3)), T.m("MULTIPLY_ADD", uv[1], 2.0, T.mul(rd, 3.9)), 0)
    c = T.img(load(D+"Color.jpg", "sRGB"), q, interp="Cubic").outputs["Color"]; h = T.sep(T.img(load(D+"Displacement.jpg", "Non-Color"), q, interp="Cubic").outputs["Color"])[0]; rr = T.sep(T.img(load(D+"Roughness.jpg", "Non-Color"), q).outputs["Color"])[0]
    n1 = T.noise(O, 9, 4, .6); n2 = T.noise(O, 70, 3, .6); w = T.noise(tc.outputs["UV"], 26, 3, .6); ring = T.add(T.vm("LENGTH", tc.outputs["UV"]), T.mul(w, .0045)); k = T.m("MULTIPLY_ADD", T.m("SINE", T.add(T.mul(ring, 2*math.pi/.0034), T.mul(T.m("SINE", T.mul(ring, 2*math.pi/.0141)), 1.1))), .5, .5); k = T.m("POWER", k, 2.6); ec = T.mix(T.mul(k, T.m("MULTIPLY_ADD", w, .7, .35)), (.46, .315, .180), (.27, .160, .080)); ec = T.vm("SCALE", ec, scale=T.m("MULTIPLY_ADD", T.noise(O, 420, 2, .6), .5, .74))
    c = T.vm("MULTIPLY", c, T.mix(T.m("FRACT", T.mul(rd, 13.7)), *tint)); c = T.mix(e, c, ec); g = T.mul(T.mul(T.ss(n1, .42, .78), T.m("MULTIPLY_ADD", n2, .8, .5)), grime); c = T.mix(g, c, (.115, .080, .052)); T.L(c, b.inputs["Base Color"])
    T.L(T.m("MINIMUM", T.add(T.m("MULTIPLY_ADD", rr, .75, .20), T.mul(e, .12)), .95), b.inputs["Roughness"]); b.inputs["Specular IOR Level"].default_value = .32; bp = T.n("ShaderNodeBump"); bp.inputs["Strength"].default_value = .55; bp.inputs["Distance"].default_value = .0012; T.L(T.add(T.mix(e, h, T.mul(k, .5)), T.mul(n2, .16)), bp.inputs["Height"]); T.L(bp.outputs[0], b.inputs["Normal"]); return m
def wuv(me, ax, seed):
    """木纹的贴图坐标（米）：V 顺着板子的长边，U 横过来；锯口那两面记在 end 里，坐标从树心算起"""
    r = np.random.RandomState(seed); n = len(me.polygons); g = lambda d, k, m_, t_=np.float32: (lambda a: (d.foreach_get(k, a), a)[1])(np.empty(m_, t_)); co = g(me.vertices, "co", 3*len(me.vertices)).reshape(-1, 3); li = g(me.loops, "vertex_index", len(me.loops), np.int32); nr = np.abs(g(me.polygons, "normal", 3*n).reshape(-1, 3)); lt = g(me.polygons, "loop_total", n, np.int32); fi = np.repeat(np.arange(n), lt); b, c = [k for k in range(3) if k != ax]
    end = nr[:, ax] > .75; ac = np.where(nr[:, b] > nr[:, c], c, b); P = co[li]; ou, ov = r.uniform(0, 3, 2); a = r.uniform(0, 6.28); E = end[fi]; U = np.where(E, P[:, b]+.075*math.cos(a), P[np.arange(len(li)), ac[fi]]+ou+.21*(ac[fi] == c)); V = np.where(E, P[:, c]+.075*math.sin(a), P[:, ax]+ov); u = (me.uv_layers[0] if me.uv_layers else me.uv_layers.new(name="UVMap")); u.data.foreach_set("uv", np.stack([U, V], 1).astype(np.float32).ravel()); me.attributes.new("end", "FLOAT", "FACE").data.foreach_set("value", end.astype(np.float32)); return me
def fuse(name, parts):
    """几块板拼成一个网格（托盘），贴图坐标一起带过去"""
    C, F, U, E, k = [], [], [], [], 0
    for me, o in parts: n = len(me.vertices); a = np.empty(3*n, np.float32); me.vertices.foreach_get("co", a); C.append(a.reshape(-1, 3)+np.array(o, np.float32)); F += [[v+k for v in p.vertices] for p in me.polygons]; u = np.empty(2*len(me.loops), np.float32); me.uv_layers[0].data.foreach_get("uv", u); U.append(u); e = np.empty(len(me.polygons), np.float32); me.attributes["end"].data.foreach_get("value", e); E.append(e); k += n
    q = bpy.data.meshes.new(name); q.from_pydata(np.concatenate(C).tolist(), [], F); q.uv_layers.new(name="UVMap").data.foreach_set("uv", np.concatenate(U)); q.attributes.new("end", "FLOAT", "FACE").data.foreach_set("value", np.concatenate(E)); q.polygons.foreach_set("use_smooth", np.ones(len(F), bool)); q.set_sharp_from_angle(angle=math.radians(50)); return q
def wool(seed, n, hw, hl, h, K=26):
    """木丝：一根根又薄又长的卷曲木条，乱着铺一层"""
    r = np.random.RandomState(seed); p = np.stack([r.uniform(-hw, hw, n), r.uniform(-hl, hl, n), r.uniform(.002, h, n)], 1); a = r.uniform(0, 6.28, n); da = r.normal(0, .17, n); L = r.uniform(.07, .19, n)/K; w = r.uniform(.0005, .0012, n); tw = r.uniform(0, 6.28, n); dt = r.normal(0, .28, n); ph = r.uniform(0, 6.28, n); pz = r.uniform(.2, .65, n); co = np.empty((n, K, 2, 3), np.float32)
    for j in range(K):
        a += da+r.normal(0, .11, n); p = p+np.stack([np.cos(a)*L, np.sin(a)*L, np.sin(j*pz+ph)*L*.75], 1); p[:, 0] = np.clip(p[:, 0], -hw, hw); p[:, 1] = np.clip(p[:, 1], -hl, hl); p[:, 2] = np.clip(p[:, 2], .001, h*1.15); tw += dt; s = np.stack([-np.sin(a)*np.cos(tw), np.cos(a)*np.cos(tw), np.sin(tw)], 1)*w[:, None]; co[:, j, 0] = p-s; co[:, j, 1] = p+s
    i, j = np.meshgrid(np.arange(n), np.arange(K-1), indexing="ij"); k = ((i*K+j)*2).ravel(); f = np.stack([k, k+1, k+3, k+2], 1); me = bpy.data.meshes.new("wool"); me.from_pydata(co.reshape(-1, 3).tolist(), [], f.tolist()); me.polygons.foreach_set("use_smooth", np.ones(len(f), bool)); return me
def woolmat():
    m = bpy.data.materials.new("wool"); T, b, out = fresh(m); g = T.n("ShaderNodeNewGeometry").outputs["Random Per Island"]; T.L(T.mix(g, (.36, .235, .125), (.66, .49, .30)), b.inputs["Base Color"]); b.inputs["Roughness"].default_value = .62; b.inputs["Specular IOR Level"].default_value = .35; return m
def board(name, cx, w, h, th, r, m, flip=False, seed=0):
    """木托：上沿按弹体挖出半圆；flip：压在上面的那根"""
    P = [(-w/2, -h), (w/2, -h), (w/2, 0)]
    for c in sorted(cx, reverse=True): P += [(c+r*math.cos(a), -r*math.sin(a)) for a in np.linspace(0, math.pi, 25)]
    P.append((-w/2, 0)); sg = -1 if flip else 1; bm = bmesh.new(); f = bm.faces.new([bm.verts.new((x*sg, -th/2, z*sg)) for x, z in P]); g = bmesh.ops.extrude_face_region(bm, geom=[f]); bmesh.ops.translate(bm, verts=[v for v in g["geom"] if isinstance(v, bmesh.types.BMVert)], vec=(0, th, 0)); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bmesh.ops.bevel(bm, geom=[q for q in bm.edges if len(q.link_faces) == 2 and q.calc_face_angle(0) > .7], offset=.0013, segments=2, affect="EDGES"); bmesh.ops.triangulate(bm, faces=[q for q in bm.faces if len(q.verts) > 4]); me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free(); me.polygons.foreach_set("use_smooth", np.ones(len(me.polygons), bool)); me.set_sharp_from_angle(angle=math.radians(40)); wuv(me, 0, seed); return ob(name, me, m)
def arc(name, r0, r1, a0, a1, L, m, n=30):
    """一段圆弧条，沿 y 长 L：绒垫、橡胶夹垫"""
    A = np.linspace(a0, a1, n); co = [(q*math.cos(a), y, q*math.sin(a)) for a in A for q in (r0, r1) for y in (-L/2, L/2)]; f = []
    for i in range(n-1): k = 4*i; j = k+4; f += [(k, k+1, j+1, j), (k+2, j+2, j+3, k+3), (k, j, j+2, k+2), (k+1, k+3, j+3, j+1)]
    f += [(0, 2, 3, 1), (4*n-4, 4*n-3, 4*n-1, 4*n-2)]; me = bpy.data.meshes.new(name); me.from_pydata(co, [], f); bm = bmesh.new(); bm.from_mesh(me); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(me); bm.free(); return ob(name, me, m)
def cards(ms, x, y, z, w, h, xs):
    L = []
    for dx, dy in xs: me = bpy.data.meshes.new("mc"); me.from_pydata([(0, -w/2, -h/2), (0, w/2, -h/2), (0, w/2, h/2), (0, -w/2, h/2)], [], [(0, 1, 2, 3)]); me.materials.append(ms); q = bpy.data.objects.new("mc", me); q.location = (x+dx, y+dy, z); bpy.context.scene.collection.objects.link(q); q.visible_shadow = False; L.append(q)
    return L
def fogmat(name, col, k, w, h, f, thr=(.34, .72), up=0.0):
    """一团雾：中间浓边上淡，里头翻滚；浓淡用物体颜色的红通道调"""
    ms = bpy.data.materials.new(name); T, _, out = fresh(ms); O = T.sep(T.n("ShaderNodeTexCoord").outputs["Object"]); oi = T.n("ShaderNodeObjectInfo"); a = T.sep(oi.outputs["Color"]); nz = T.n("ShaderNodeTexNoise"); nz.noise_dimensions = "4D"; T.L(T.comb(T.mul(oi.outputs["Random"], 9), T.mul(O[1], f), T.add(T.mul(O[2], f*.8), T.mul(a[1], -up))), nz.inputs["Vector"]); nz.inputs["Scale"].default_value = 1.0; nz.inputs["Detail"].default_value = 6; nz.inputs["Roughness"].default_value = .58; T.L(a[1], nz.inputs["W"]); rr = T.add(T.m("POWER", T.mul(O[1], 2/w), 2.0), T.m("POWER", T.mul(O[2], 2/h), 2.0)); al = T.mul(T.mul(T.m("SUBTRACT", 1.0, T.ss(rr, .02, 1.0)), T.ss(nz.outputs[0], *thr)), a[0]); e = T.n("ShaderNodeEmission"); e.inputs[0].default_value = (*col, 1); e.inputs[1].default_value = k; tr_ = T.n("ShaderNodeBsdfTransparent"); mx = T.n("ShaderNodeMixShader"); T.L(al, mx.inputs[0]); T.L(tr_.outputs[0], mx.inputs[1]); T.L(e.outputs[0], mx.inputs[2]); T.L(mx.outputs[0], out.inputs[0]); ms.cycles.emission_sampling = "NONE"; return ms
# ---------------------------------------------------------------- 各工位的动作：都只跟 f（这一停里走了几成）有关
DW = [(-9, 3.0), (4.3, 7.9), (8.9, 11.4), (12.4, 17.4), (18.4, 21.4), (22.4, 25.3), (26.6, 28.0), (29.0, 31.0), (32.0, 60)]      # 每一停的起止拍
def phase(t):
    b = t/BT
    for i, (a, c) in enumerate(DW):
        if a <= b <= c: return i, (b-a)/(c-a)
    return -1, 0.0
FH = [(b-4.3)/3.6 for b in (5, 6, 7)]
def die(f, D):
    """压机套筒下沿离台面多高"""
    z = .74; 
    for h in FH:
        d = (f-h)*D
        if -.115 < d <= 0: z = min(z, .012+.728*(1-((d+.115)/.115)**2.4))
        elif 0 < d <= .075: z = .012
        elif .075 < d < .36: z = min(z, .012+.728*ss(d, .075, .36))
    return z
def kind1(f): return "b123"[sum(f >= h for h in FH)]
def cutz(f): return .004+.500*ss(f, .05, .95)*1.0 if f > .05 else 0.0
def hotof(u, i, f, t):
    if u < .999: return 1.0-.06*max(u, 0)
    if u < 1.001: return .94+(.10*sum(math.exp(-max(f-h, 0)*3.6*BT/.10) for h in FH if f >= h) if i >= 1 or i == 0 else 0)
    if u < 1.999: return .94-.06*(u-1)
    if u < 2.001: return .88-.80*ss(f, .05, .92)
    return max(0.0, .08*(1-(u-2)*1.6))
class Make:
    def __init__(s):
        st = s.st_ = mat("steel", (0.46, 0.45, 0.44), 0.24, 1.0, wear=.8); dk = s.dk = mat("dark", (0.07, 0.07, 0.072), 0.42, 0.7, wear=.5); gn = mat("mach", (.030, .052, .058), .42, 0.0, wear=.55, coat=.2); yl = mat("yel", (.50, .27, .015), .45, 0.0, wear=.7); cu = s.cu = copper(); br = mat("gold", (.80, .56, .16), .22, 1.0, wear=.3); rb = mat("rubber", (.012, .012, .013), .55, 0.0, wear=.1); fw = mat("furn", (.055, .050, .048), .62, .55, wear=.4); red = mat("redp", (.42, .030, .018), .30, 0.0, wear=.1, coat=.6); pm = piecemat(); r = np.random.RandomState(2); s.x = X_L; C = lambda n, z, m, l, **k: ob(n, cube(n, z, k.get("bev", .004)), m, l, k.get("rot", (0, 0, 0))); cyl = lambda n, r_, h, m, l, rot=(0, 0, 0), seg=32: ob(n, turn(n, [(0, 0), (0, r_), (h, r_), (h, 0)], seg), m, l, rot)
        # ---- 弹体各阶段的网格
        s.M = {}; nk = neck(); cp = capmesh(); rg = turn("ring", RING, 128, 60)
        for k in "b123f": me, s.cs, s.sn = lathe_mesh("p"+k); shape(me, s.cs, s.sn, SHP[k]); s.M[k] = me
        s.M["c"], _, _ = lathe_mesh("pc"); shape(s.M["c"], s.cs, s.sn, SHP["f"]); s.rough_r, s.fine_r = SHP["3"][:, 1].copy(), SHP["f"][:, 1].copy()
        for me in s.M.values(): me.materials.append(pm)
        cp.materials.append(pm); nk.materials.append(pm); rg.materials.append(cu); s.cap_me, s.ring_me = cp, rg; s.pc = []
        for L, x in enumerate(X_L):
            for i in range(-3, 10):
                o = ob("p", s.M["b"]); q = dict(o=o, i=i, L=L, n=ob("n", nk), g=ob("g", rg), c=ob("c", cp), f=ob("cup", s.__dict__.setdefault("cupm", turn("cup", [(-.030, 0), (-.030, .098), (-.024, .104), (.006, .104), (.014, .097), (.014, .080), (.003, .078)], 64)))); q["f"].data.materials.append(dk) if not q["f"].data.materials else None; s.pc.append(q)
        # ---- 床身：一条条厚实的传送床，两边导轨、螺栓、链板
        L0, L1 = -2.4, 8*PI+.55
        for x in X_L:
            C("bed", (.30, L1-L0, .12), gn, (x, (L0+L1)/2, -.110), bev=.01); [C("rl", (.030, L1-L0, .036), st, (x+sg*.135, (L0+L1)/2, -.036)) for sg in (-1, 1)]; [C("rs", (.024, L1-L0, .10), dk, (x+sg*.165, (L0+L1)/2, -.10)) for sg in (-1, 1)]
            for i in range(int((L1-L0)/.145)):
                for sg in (-1, 1): ob("bolt", (s.__dict__.setdefault("bm", turn("bolt", [(0, 0), (0, .0085), (.006, .0085), (.008, .006), (.008, 0)], 6, 20))), st, (x+sg*.177, L0+.07+i*.145, -.10), (0, sg*math.pi/2, 0))
            for i in range(9): C("leg", (.26, .09, .76), dk, (x, L0+.3+i*(L1-L0-.6)/8, -.55), bev=.008)
        C("floor", (26, 50, .05), dk, (-2, 12, -.95))
        # ---- 炉子
        W0, W1 = -5.2, 2.6; C("ft", (W1-W0, .55, 1.9), fw, ((W0+W1)/2, FUR, .72+.95), bev=.02); C("fb", (W1-W0, .55, .84), fw, ((W0+W1)/2, FUR, -.13-.42), bev=.02); op = sorted(list(X_L)+[-.95, -2.85]); ed = [W0]+[v for x in op for v in (x-.23, x+.23)]+[W1]
        for a, b in zip(ed[::2], ed[1::2]): C("fp", (b-a, .55, .90), fw, ((a+b)/2, FUR, .27), bev=.012)
        ob("fg", cube("fg", (W1-W0-.3, .02, 1.0)), glow("fire", (1.0, .30, .05), 9), ((W0+W1)/2, FUR-1.15, .30)); ob("fg2", cube("fg2", (W1-W0-.3, 1.0, .02)), glow("fire2", (1.0, .25, .035), 6), ((W0+W1)/2, FUR-.75, .715))
        for i in range(17): C("rib", (.05, .10, 1.7), dk, (W0+.2+i*(W1-W0-.4)/16, FUR+.30, 1.62), bev=.006)
        [cyl("pipe", .050, W1-W0, st, (W0, FUR+.42, z), (0, math.pi/2, 0)) for z in (.93, 1.08)]; C("slot", (.62, .02, .035), glow("slotg", (1.0, .32, .06), 20), (1.30, FUR+.28, .62)); [ob("gau", turn("gau", [(0, 0), (0, .055), (.03, .055), (.03, .045), (.026, 0)], 28), st, (.85+i*.30, FUR+.275, .92), (-math.pi/2, 0, 0)) for i in range(3)]; [cyl("pp", .022, 1.6, st, (.72+i*.09, FUR+.34, -.9)) for i in range(4)]
        for y, e in ((FUR+.32, 60), (-.60, 34), (.15, 14)): area("hot", (-1.9, y, .82), (-1.9, y+.1, 0), .5, e, (1.0, .30, .07), 4.6); area("hot2", (.46, y, .10), (-.4, y, .20), .25, e*.10, (1.0, .30, .07), .6)
        # 两条线中间还有烧红的钢坯一根挨一根往外滚
        s.fd = []; bl = s.M["b"]
        for x in (-.95, -2.85):
            C("fbed", (.26, 3.0, .10), gn, (x, .05, -.10), bev=.01); C("fbox", (.50, .75, .95), gn, (x, 1.95, .28), bev=.02); C("fsl", (.30, .02, .42), rb, (x, 1.572, .17)); [C("frl", (.02, 3.0, .05), st, (x+sg*.12, .05, -.04)) for sg in (-1, 1)]
            for i in range(16): s.fd.append((ob("fb", bl), x, i*.215))
        # ---- 工位机器，每条线一套
        s.mv = []
        for L, x in enumerate(X_L): s.mv.append(s.stations(x, L == 0, C, cyl, st, dk, gn, yl, cu, br, rb, red, pm))
        # ---- 木箱：木板钉的，四角包铁，里头两道垫绒的木托，左右两枚已经压好扣好
        wd = s.wd = pine(); PK = lambda n, z, l, ax, sd, bev=.002: ob(n, wuv(cube(n, z, bev), ax, sd), wd, l); felt = mat("felt", (.030, .060, .034), .95, 0.0, wear=.0, tile=9.0); bx, by, AX = s.box = (.24, 8*PI+1.30, -.42); X3 = (-.26, 0.0, .26); s.lo = (-.18, .05); HW, HL = .430, .560; zf = AX-.128      # AX：弹体轴线的高；lo：两道托离箱子中心多远
        for i in range(8): PK("fl", (.106, 2*HL, .020), (bx-HW+.055+i*.1072, by, zf-.010), 1, 10+i)
        for i in range(3):
            z = zf+.042+i*.0865; [PK("sw", (.022, 2*HL, .083), (bx+sg*(HW+.011), by, z), 1, 30+i*2+sg, .003) for sg in (-1, 1)]; [PK("ew", (2*HW+.044, .022, .083), (bx, by+sg*(HL+.011), z), 0, 50+i*2+sg, .003) for sg in (-1, 1)]
        for sx in (-1, 1):
            for sy in (-1, 1):
                C("cb", (.0025, .060, .262), dk, (bx+sx*(HW+.0235), by+sy*(HL-.012), zf+.130), bev=.0008); C("cb", (.060, .0025, .262), dk, (bx+sx*(HW-.012), by+sy*(HL+.0235), zf+.130), bev=.0008)
                for i in range(3):
                    z = zf+.042+i*.0865; ob("nail", turn("nail", [(0, 0), (0, .006), (.002, .0055), (.0035, .003), (.0038, 0)], 16), st, (bx+sx*(HW+.0245), by+sy*(HL-.012), z), (0, sx*math.pi/2, 0)); ob("nail", turn("nail", [(0, 0), (0, .006), (.002, .0055), (.0035, .003), (.0038, 0)], 16), st, (bx+sx*(HW-.012), by+sy*(HL+.0245), z), (-sy*math.pi/2, 0, 0))
        [hose([(bx-.09, by+sg*(HL+.030), zf+.17), (bx-.05, by+sg*(HL+.075), zf+.125), (bx+.05, by+sg*(HL+.075), zf+.125), (bx+.09, by+sg*(HL+.030), zf+.17)], .010, felt) for sg in (-1, 1)]; C("tbl", (1.05, 1.30, .05), dk, (bx, by, zf-.046)); [C("tl", (.09, .09, .34), dk, (bx+a*.42, by+b*.52, zf-.24)) for a in (-1, 1) for b in (-1, 1)]
        fin = s.finished(pm); RB = .0772; s.bars = []; s.clips = []; s.clipst = bpy.data.materials.new("clipst"); s.clipst.use_nodes = True; q_ = s.clipst.node_tree.nodes["Principled BSDF"]; q_.inputs["Base Color"].default_value = (.58, .56, .52, 1); q_.inputs["Metallic"].default_value = 1; q_.inputs["Roughness"].default_value = .30
        for y in s.lo:
            q = board("sad", X3, 2*HW, .128, .045, RB, wd, seed=70 if y > 0 else 71); q.location = (bx, by+y, AX)
            for x in X3: q = arc("ft", .0727, .0774, math.pi, 2*math.pi, .052, felt); q.location = (bx+x, by+y, AX)
            for x in X3:
                bar = board("bar", (0,), .196, .104, .045, RB, wd, True, 80+int(round(x*4))+(3 if y > 0 else 0)); fb = arc("fb", .0727, .0774, .03, math.pi-.03, .052, felt); fb.parent = bar; cl = []
                for sg in (-1, 1): C("bp", (.030, .049, .0025), dk, (sg*.080, 0, .1035), bev=.0008).parent = bar; k = ob("clip", s.clipmesh(sg), s.clipst); k.location = (sg*.0965, 0, .1050); k.parent = bar; ob("cs", turn("cs", [(0, 0), (0, .0045), (.003, .0045), (.0036, .003), (.0036, 0)], 14), st, (sg*.080, .016, .1048)).parent = bar; ob("cs", turn("cs", [(0, 0), (0, .0045), (.003, .0045), (.0036, .003), (.0036, 0)], 14), st, (sg*.080, -.016, .1048)).parent = bar; cl.append((k, sg))
                if x == 0: s.bars.append((bar, y)); s.clips += cl; bar.location = (bx, by+y, 3)
                else: bar.location = (bx+x, by+y, AX); [setattr(k, "rotation_euler", (0, sg*(math.pi/2+.03), 0)) for k, sg in cl]
        for x in (-.26, .26): ob("in", fin, None, (bx+x, by-.31, AX), (-math.pi/2, 0, 0)).color = (0, 1.2, 1, 1.01)
        ob("wool", wool(5, 6200, HW-.004, HL-.004, .034), woolmat(), (bx, by, zf))      # 箱底垫的木丝
        r.uniform(size=540)
        s.lid = bpy.data.objects.new("lid", None); bpy.context.scene.collection.objects.link(s.lid)
        for i in range(8): PK("lp", (.104, 2*HL+.05, .020), (-HW+.055+i*.1072, 0, 0), 1, 100+i).parent = s.lid
        [PK("lb", (2*HW+.03, .085, .022), (0, y, .021), 0, 120+int(y > 0), .003).__setattr__("parent", s.lid) for y in (-.34, .34)]; [C("ls", (2*HW+.05, .030, .0025), dk, (0, y, .033), bev=.0008).__setattr__("parent", s.lid) for y in (-.34, .34)]
        # ---- 抱爪：两片带橡胶垫的弧形夹板，跟着弹体一起翻；上头一根立杆
        s.gp = bpy.data.objects.new("grip", None); bpy.context.scene.collection.objects.link(s.gp); s.jw = []
        for sg in (-1, 1):
            j = bpy.data.objects.new("jaw", None); bpy.context.scene.collection.objects.link(j); j.parent = s.gp; s.jw.append((j, sg)); pad = arc("pad", .0732, .0860, -.92, .92, .115, rb); pad.rotation_euler = (math.pi/2, 0, 0 if sg > 0 else math.pi); pad.location = (0, 0, .245); pad.parent = j
            for k in range(7): u = arc("rib", .0855, .0880, -.80, .80, .006, rb); u.rotation_euler = pad.rotation_euler; u.location = (0, 0, .245+(k-3)*.0155); u.parent = j
            C("jp", (.013, .150, .085), st, (sg*.0945, -.060, .245), bev=.003).parent = j; C("jr", (.020, .030, .095), dk, (sg*.0985, -.015, .245), bev=.003).parent = j; [ob("jb", turn("jb", [(0, 0), (0, .0065), (.004, .0065), (.005, .004), (.005, 0)], 6), dk, (sg*.1010, -.085, .245+k*.028), (0, sg*math.pi/2, 0)).__setattr__("parent", j) for k in (-1, 1)]
        C("palm", (.250, .050, .110), gn, (0, -.160, .245), bev=.006).parent = s.gp; cyl("cyl", .020, .180, st, (-.090, -.128, .245), (0, math.pi/2, 0)).parent = s.gp; cyl("wr", .052, .055, dk, (0, -.185, .245), (math.pi/2, 0, 0)).parent = s.gp; s.led8 = ob("led8", turn("led8", [(0, 0), (0, .007), (.004, .006), (.006, 0)], 14), glow("led8", (.15, 1.0, .30), 22), (.126, -.150, .270), (0, math.pi/2, 0)); s.led8.parent = s.gp
        s.mast = C("mast", (.075, .075, 2.6), gn, (0, 0, 9), bev=.006); s.mst2 = cyl("mst2", .024, 2.6, st, (0, 0, 9)); s.gh = [ob("gh", cube("gh", (.012, .012, 2.3), .004), rb, (0, 0, 9)) for _ in (0, 1)]
        s.top = area("top", (bx+.75, by+.05, 1.75), (bx, by, AX), .035, 0, (1.0, .90, .76), .9)
        # ---- 成品：木托盘上一片一片，一直排到厂房尽头
        lo = s.finished(pm, 36); k = 0; y1 = by+1.25; pw = pine("pallet", ((.42, .33, .25), (.66, .52, .39)), .62); pl = fuse("pal", [(wuv(cube("a", (.98, .128, .020), .002), 0, 200+i), (0, (i-3)*.142, .040)) for i in range(7)]+[(wuv(cube("a", (.075, .98, .062), .003), 1, 210+i), (i*.44, 0, -.001)) for i in (-1, 0, 1)]+[(wuv(cube("a", (.98, .100, .018), .002), 0, 220+i), (0, i*.43, -.041)) for i in (-1, 0, 1)])
        for a in range(-9, 4):
            for b in range(0, 12):
                X, Y = a*1.02-.10, y1+b*1.12
                if X > -.6 and X < 1.2 and b < 1: continue
                ob("pal", pl, pw, (X, Y, -.86))
                for i in range(4):
                    for j in range(4): o = ob("fs", lo, None, (X+(i-1.5)*.225+r.uniform(-.004, .004), Y+(j-1.5)*.225+r.uniform(-.004, .004), -.81), (0, 0, r.uniform(0, 6.28))); o.color = (0, 1, 1, 1.01); k += 1
        print("成品", k, "枚", flush=True)
        # ---- 厂房
        wn = bpy.data.materials.new("win"); T, _, out = fresh(wn); P_ = T.n("ShaderNodeNewGeometry").outputs["Position"]; n1 = T.noise(P_, 1.1, 4, .6); n2 = T.noise(P_, 9.0, 5, .65); zz = T.sep(P_)[2]; e = T.n("ShaderNodeEmission"); T.L(T.mix(n1, (.30, .46, .70), (.58, .70, .86)), e.inputs[0]); T.L(T.mul(T.mul(T.ss(n2, .25, .70, .25, 1.0), T.ss(zz, .3, 2.6, .35, 1.0)), .80), e.inputs[1]); T.L(e.outputs[0], out.inputs[0]); wn.cycles.emission_sampling = "NONE"; XW = -10.2
        for i in range(16):
            y = -3.0+i*2.1; ob("win", cube("win", (.02, 1.30, 3.2)), wn, (XW, y, 2.0)); [C("mu", (.05, .035, 3.24), dk, (XW+.05, y-.65+j*.325, 2.0)) for j in range(5)]; [C("mh", (.05, 1.34, .035), dk, (XW+.05, y, .42+j*.53)) for j in range(7)]
        C("wall", (.10, 40, 7.0), dk, (XW-.17, 10, 2.0)); C("dado", (.14, 40, 1.35), dk, (XW+.05, 10, -.27)); [C("col", (.22, .22, 6.0), dk, (X, -3+i*2.6, 2.0), bev=.01) for i in range(13) for X in (XW+.5, 4.2)]; [C("beam", (15, .14, .22), dk, (-3, -3+i*2.6, 3.6), bev=.01) for i in range(13)]
        for i in range(12):
            for X in (-6.0, -2.6, 1.0): C("lampb", (.34, .34, .10), dk, (X, -2.0+i*2.4, 3.05), bev=.02); ob("lamp", cube("lamp", (.28, .28, .012)), glow("lampg", (1.0, .80, .55) if i % 3 else (.72, .86, 1.0), 34), (X, -2.0+i*2.4, 2.99))
        yb = 6*PI-.32; s.lt = [area("slit", (-1.1, .9+i*1.5, 2.0), (-.2, .9+i*1.5+.2, .25), .14, 40, BL if i % 2 else AM, 1.1) for i in range(6)]+[area("rev", (-3, 8*PI+3+i*3.2, 2.9), (-3, 8*PI+3+i*3.2, -1), .5, 620, (.80, .88, 1.0) if i % 2 else (1.0, .82, .60), 7) for i in range(4)]; s.key = area("key", (0, 0, 3), (0, 0, 0), .16, 10, AM, .8); s.rim = area("rim", (0, 0, 3), (0, 0, 0), .10, 10, BL, .9); s.fil = area("fil", (0, 0, 3), (0, 0, 0), .10, 6, WM, 1.0); s.pop = area("pop", (.30, PI, .10), (0, PI, .2), .3, 0, (1.0, .42, .12), .3); s.pop.visible_glossy = False; s.cam = cam((0, 0, 1), (0, 1, 0), 50, 2.8, 1.0); s.path()
    def clipmesh(s, sg):
        """弹簧扣：一根销子、一片带翻边的扣板，扣下去压在木托侧面"""
        bm = bmesh.new(); K = CubicSpline([0, 1, 2.6, 4, 5.1, 5.6, 5.95], [(0, .0041), (.010, .0047), (.026, .0033), (.040, .0041), (.0502, .0066), (.0538, .0102), (.0524, .0132)]); a = np.linspace(0, 5.95, 44); p = K(a); d = K(a, 1); d /= np.linalg.norm(d, axis=1)[:, None]; q = np.stack([-d[:, 1], d[:, 0]], 1)*.0008; P = [tuple(v) for v in p-q]+[tuple(v) for v in (p+q)[::-1]]; f = bm.faces.new([bm.verts.new((sg*x, -.0095, z)) for x, z in P]); g = bmesh.ops.extrude_face_region(bm, geom=[f]); bmesh.ops.translate(bm, verts=[v for v in g["geom"] if isinstance(v, bmesh.types.BMVert)], vec=(0, .019, 0)); n = 24
        for y0, y1, r in ((-.016, .016, .0044),):
            a = [[bm.verts.new((r*math.cos(q), y, r*math.sin(q)+.0010)) for q in np.linspace(0, 6.2832, n, endpoint=False)] for y in (y0, y1)]
            for i in range(n): bm.faces.new((a[0][i], a[0][(i+1) % n], a[1][(i+1) % n], a[1][i]))
            bm.faces.new(a[0]); bm.faces.new(a[1])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bmesh.ops.triangulate(bm, faces=[q for q in bm.faces if len(q.verts) > 4]); me = bpy.data.meshes.new("clip"); bm.to_mesh(me); bm.free(); me.polygons.foreach_set("use_smooth", np.ones(len(me.polygons), bool)); me.set_sharp_from_angle(angle=math.radians(35)); return me
    def finished(s, pm, n=96):
        """成品：弹体 + 铜环 + 弹尖合成一个网格，三种材质不变"""
        P = [(0, 0)]+[tuple(p) for p in PB[:-1]]+[(.5000, .0513)]+PC[3:]; me = turn("fin", P, n, 34); me.materials.append(pm); me.materials.append(s.cu); a = turn("r2", [(z+.056, q) for z, q in RING], n, 60); bm = bmesh.new(); bm.from_mesh(me); k = len(bm.faces); bm.from_mesh(a); bm.faces.ensure_lookup_table()
        for f in bm.faces[k:]: f.material_index = 1
        for f in bm.faces: f.smooth = True
        bm.to_mesh(me); bm.free(); me.update(); return me
    def stations(s, x, hero, C, cyl, st, dk, gn, yl, cu, br, rb, red, pm):
        d = {}; Y = lambda k: k*PI
        def sh(me, v): me.transform(__import__("mathutils").Matrix.Translation(v)); return me
        ringp = lambda R, w: [(-w, R), (0, R+w), (w, R), (0, R-w), (-w, R)]
        for k in range(1, 8):      # 每个工位后面一根立柱，柱子之间垂着管线
            C("post", (.09, .09, 2.5), gn, (x-.46, Y(k)+.44, .35), bev=.008); C("pbx", (.11, .16, .24), dk, (x-.39, Y(k)+.44, .95), bev=.008); ob("led", turn("led", [(0, 0), (0, .008), (.006, .006), (.008, 0)], 12), glow("pled", ((.2, 1.0, .35), (1.0, .45, .10), (1.0, .10, .05))[k % 3], 14), (x-.333, Y(k)+.40, 1.02), (0, math.pi/2, 0))
            [hose([(x-.46, Y(k)+.44, 1.52-.05*j), (x-.44+.03*j, Y(k)+.92, 1.18-.09*j), (x-.46, Y(k)+1.39, 1.52-.05*j)], .011, rb) for j in range(3 if k < 7 else 0)]
        # 1 锻压机：四根立柱、横梁、套筒模
        y = Y(1); [cyl("pc", .034, 1.80, st, (x+a*.245, y+b*.245, -.05)) for a in (-1, 1) for b in (-1, 1)]; [cyl("pn", .056, .05, dk, (x+a*.245, y+b*.245, -.05), seg=6) for a in (-1, 1) for b in (-1, 1)]; C("pt", (.66, .66, .30), gn, (x, y, 1.80), bev=.02); C("pst", (.012, .60, .07), yl, (x+.332, y, 1.73)); C("pbase", (.60, .60, .075), gn, (x, y, -.085), bev=.01); d["head"] = C("head", (.61, .61, .13), gn, (x, y, 2), bev=.015); C("hst", (.012, .56, .035), yl, (.306, 0, 0)).parent = d["head"]; d["sleeve"] = ob("slv", turn("slv", [(0, .094), (0, .146), (.030, .152), (.10, .152), (.105, .143), (.52, .143), (.525, .162), (.60, .162), (.60, .094), (0, .094)], 72), st, (x, y, 2)); d["ram"] = cyl("ram", .080, 1.3, st, (x, y, 2)); [hose([(x+.10, y+a*.31, 1.95), (x+.30, y+a*.40, 1.45), (x+.24, y+a*.38, .95), (x-.30, y+a*.40, .72)], .013, rb) for a in (-1, 1)]
        # 2 水雾冷却：两圈喷管
        y = Y(2)
        for z in (.10, .40): ob("rg", turn("rg", ringp(.195, .011), 64, 60), st, (x, y, z)); [ob("nz", turn("nz", [(0, .004), (0, .010), (.022, .010), (.030, .005), (.030, .004)], 16), br, (x+.183*math.cos(a), y+.183*math.sin(a), z), (0, -math.pi/2, a)) for a in np.linspace(0, 2*math.pi, 10, endpoint=False)]
        [cyl("rs", .012, 1.2, st, (x-.195, y+a, -.05)) for a in (-.02,)]; s.__dict__.setdefault("steam", fogmat("steam", (.74, .82, .92), .62, 1.05, 1.35, 5.0, (.36, .68), 1.0)); d["steam"] = cards(s.steam, x, y, .46, 1.05, 1.35, ((.21, .02), (.03, -.03), (-.17, .02)))
        # 3 立车：立柱、溜板、刀杆、金色刀片、卡盘
        y = Y(3); C("tc", (.15, .13, 1.35), gn, (x-.03, y+.52, .48), bev=.01); [C("tr", (.022, .02, 1.20), st, (x-.03+a*.045, y+.447, .48)) for a in (-1, 1)]; d["slide"] = C("slide", (.17, .075, .17), gn, (x, y, 0), bev=.01); d["tool"] = ob("tool", sh(cube("tool", (.026, .34, .024), .002), (-.003, .184, -.0160)), dk); ob("ins", sh(turn("ins", [(-.0032, 0), (-.0032, .0125), (.0032, .0125), (.0032, 0)], 4, 20), (-.001, .0118, .0025)), br).parent = d["tool"]; ob("scr", sh(turn("scr", [(0, 0), (0, .0035), (.002, .0035), (.002, 0)], 12, 20), (-.001, .0125, .0056)), st).parent = d["tool"]
        d["chuck"] = ob("chk", turn("chk", [(-.052, 0), (-.052, .118), (-.046, .124), (-.034, .124), (-.031, .119), (-.031, 0)], 64), st, (x, y, 0)); [C("jaw", (.050, .026, .030), dk, (.108*math.cos(a), .108*math.sin(a), .004), bev=.003, rot=(0, 0, a)).__setattr__("parent", d["chuck"]) for a in (0, 2.094, 4.189)]
        d["chips"] = [ob("chip", chip(i), s.st_) for i in range(9)] if hero else []
        # 4 套铜环：三爪手、六块压爪
        y = Y(4); C("arm", (.62, .075, .075), gn, (x-.20, y, 1.62), bev=.008); d["hub4"] = cyl("hub", .040, .075, dk, (x, y, 1)); cyl("hr", .017, 1.5, st, (0, 0, .07)).parent = d["hub4"]; [C("fg", (.010, .026, .150), st, (.0815*math.cos(a), .0815*math.sin(a), -.075), rot=(0, 0, a), bev=.002).__setattr__("parent", d["hub4"]) for a in (.5, 2.594, 4.689)]; [C("fa", (.055, .022, .014), dk, (.052*math.cos(a), .052*math.sin(a), .010), rot=(0, 0, a), bev=.002).__setattr__("parent", d["hub4"]) for a in (.5, 2.594, 4.689)]; d["ring"] = ob("ringh", s.ring_me, None, (x, y, 1)); d["jaws"] = [(C("jw", (.085, .070, .026), st, (x, y, .056), rot=(0, 0, a), bev=.003), a) for a in np.linspace(0, 2*math.pi, 6, endpoint=False)+.26]; ob("jp", turn("jp", [(.020, .125), (.020, .245), (.036, .245), (.036, .125), (.020, .125)], 72, 60), dk, (x, y, 0))
        # 5 旋弹尖：夹头带着转
        y = Y(5); C("arm", (.62, .075, .075), gn, (x-.20, y, 1.72), bev=.008); d["hub5"] = cyl("hub", .046, .085, dk, (x, y, 1)); cyl("hr", .019, 1.5, st, (0, 0, .08)).parent = d["hub5"]; ob("hk", turn("hk", [(-.030, .020), (-.030, .040), (0, .046), (0, .020)], 48), br).parent = d["hub5"]; [C("fg", (.011, .020, .118), st, (.0565*math.cos(a), .0565*math.sin(a), -.075), rot=(0, 0, a), bev=.002).__setattr__("parent", d["hub5"]) for a in (.9, 2.994, 5.089)]; d["cap"] = ob("caph", s.cap_me, None, (x, y, 1)); d["cap"].color = (0, 1.2, 1, 0)
        # 6 喷漆房
        y = Y(6)-.32; C("hood", (.86, .44, .07), gn, (x-.10, y, .94), bev=.01); [C("hp", (.045, .045, 1.9), dk, (x-.46, y+a*.19, .02)) for a in (-1, 1)]; C("hb", (.03, .42, .95), dk, (x-.44, y, .45)); ob("tube", cube("tube", (.70, .03, .018)), glow("tube", (.80, .92, 1.0), 15), (x-.08, y-.12, .898)); area("bk", (x-.05, y, .88), (x-.05, y, 0), .26, 11, (.80, .92, 1.0), .6); C("np", (.024, .024, .95), dk, (x-.27, y+.03, .42)); [ob("noz", turn("noz", [(0, 0), (0, .015), (.05, .015), (.062, .007), (.075, .007), (.075, 0)], 20), br, (x-.26, y+.03, z), (0, math.pi/2, 0)) for z in (.10, .27, .44, .58)]; s.__dict__.setdefault("mist", fogmat("mist", (.50, .60, .54), .36, .46, .78, 7.0, (.34, .72), .5)); d["mist"] = cards(s.mist, x, y, .33, .46, .78, ((.10, .02), (-.12, -.02)))
        # 7 压红圈：一只蘸着红漆的滚轮
        y = Y(7); C("wc", (.07, .07, 1.2), gn, (x-.02, y+.46, .40), bev=.006); d["wheel"] = ob("whl", turn("whl", [(-.0068, 0), (-.0068, .046), (-.0045, .052), (.0045, .052), (.0068, .046), (.0068, 0)], 56), red, (x, y, .3905)); [cyl("ax", .008, .07, st, (0, 0, -.035)).__setattr__("parent", d["wheel"])]; d["warm"] = C("warm", (.030, .30, .022), st, (x, y, .435), bev=.003); d["pot"] = cyl("pot", .030, .05, dk, (x, y, .40)); return d
    # ---------------------------------------------------------------- 主角
    def hero(s, t):
        """抱起来、翻平、送过去、慢慢落进绒托"""
        q = lambda a, c: ss(t, bt(a), bt(c)); up, rot, go, dn = q(34.95, 35.95), q(35.55, 37.15), q(35.75, 37.55), q(37.45, 39.0); bx, by, AX = s.box; y = pos(t)*PI; e = t-bt(39.0); P = np.array([0, y, 0.0])*(1-go)+np.array([bx, by-.31, 0.0])*go; P[2] = .46*up*(1-dn)+AX*dn+(.0045*math.exp(-e/.09)*abs(math.sin(e*26)) if e > 0 else 0); return P, rot*math.pi/2
    def path(s):
        K = [   # 拍, 机位相对主角, 看主角哪儿（相对）, 焦距, 侧倾
         (0.0, (1.30, 1.95, .34), (-.26, -.34, .19), 30, -2), (2.5, (1.05, .95, .30), (-.02, .0, .17), 34, -1), (4.5, (1.18, .42, .40), (0, .0, .30), 30, 0), (7.6, (1.06, -.10, .42), (0, 0, .28), 31, 0), (9.3, (1.05, -.42, .46), (0, 0, .27), 34, 1), (11.3, (.92, -.18, .36), (0, 0, .27), 36, 0),
         (12.7, (.66, .26, .13), (0, .055, .055), 48, 0), (14.9, (.64, .20, .30), (0, .055, .235), 48, -1), (17.1, (.70, .16, .56), (0, .035, .45), 48, 0), (18.75, (1.04, -.02, .78), (0, 0, .60), 30, 1), (19.9, (.62, -.16, .17), (0, 0, .080), 44, 0), (21.2, (.60, -.04, .15), (0, 0, .075), 44, 0), (22.8, (.88, .14, .80), (0, 0, .63), 33, -1), (23.5, (.70, .06, .68), (0, 0, .555), 42, -1), (25.2, (.62, -.12, .62), (0, 0, .535), 46, 0),
         (26.3, (1.32, -.14, .42), (0, .05, .325), 28, 0), (28.2, (1.24, -.30, .43), (0, 0, .325), 28, 0), (29.7, (.74, .16, .47), (0, .03, .385), 44, 0), (30.9, (.88, -.12, .48), (0, 0, .37), 38, 0), (32.7, (1.62, -1.62, 1.00), (-.60, 1.5, .10), 26, 0), (34.3, (.74, -.46, .47), (0, -.04, .27), 36, 0), (35.3, (.78, -.52, .42), (0, 0, .26), 34, 1), (36.6, (1.02, -.62, .52), (0, .10, .16), 31, 1), (38.2, (.78, -.44, .52), (0, .24, .02), 32, 0), (39.4, (.56, -.10, .36), (0, .24, .01), 36, -1), (41.0, (.42, .13, .30), (0, .25, .05), 38, -1), (42.3, (.28, .46, .30), (0, .30, .02), 33, 0), (43.7, (.085, .735, .115), (.0, .22, .028), 27, 0), (47, (.060, .735, .085), (-.005, .20, .030), 26, 0)]
        T_ = np.array([bt(k[0]) for k in K]); s.cp = PchipInterpolator(T_, np.array([k[1] for k in K])); s.cg = PchipInterpolator(T_, np.array([k[2] for k in K])); s.cl = PchipInterpolator(T_, [k[3] for k in K]); s.cr = PchipInterpolator(T_, [k[4] for k in K])
    def pose(s, t, full=True):
        """full=False：只摆位置（给运动模糊用），不换网格、不改颜色"""
        k0, f = phase(t); p0 = pos(t); D = (DW[k0][1]-DW[k0][0])*BT if k0 >= 0 else 1.0
        if k0 == 3 and full:
            z = cutz(f); w = 1/(1+np.exp((ZS-z)/.0009)); shape(s.M["c"], s.cs, s.sn, np.stack([ZS, s.rough_r*(1-w)+s.fine_r*w], 1))
        for q in s.pc:
            u = p0+q["i"]; x = s.x[q["L"]]; k = round(u) if k0 >= 0 else -9; h = q["L"] == 0 and q["i"] == 0; y = u*PI; o, n, g, c, cup = q["o"], q["n"], q["g"], q["c"], q["f"]; rot = -math.pi/2
            if k == 3: rot -= 2*math.pi*round(2.4*D)*ss(f, .02, .99)*1.0
            if k == 7: rot -= 2*math.pi*min(max((f-.05)/.9, 0), 1)
            if h and t > bt(34.9): P, r = s.hero(t); E_ = (-r, 0, 0)
            else: P, E_ = np.array([x, y, 0.0]), (0, 0, rot)
            for ob_ in (o, n, g, c): ob_.location = P; ob_.rotation_euler = E_
            cup.location = (x, y, 0); cup.rotation_euler = (0, 0, rot); Rm = __import__("mathutils").Euler(E_).to_matrix()
            g.location = Vector(P)+Rm@Vector((0, 0, .056)); n.location = Vector(P)+Rm@Vector((0, 0, -.026*(1-ss(f, .84, .95)) if k == 3 else 0))
            if not full: continue
            kd = kind1(f) if k == 1 else "b" if u < 1 else "3" if u < 2.999 else "c" if k == 3 else "f"; o.data = s.M[kd]; hide = u > 8.02 and not h or u < -1.75; o.hide_render = cup.hide_render = hide
            col = (hotof(u, q["i"], f, t), cutz(f)/.6 if k == 3 else 0.0 if u < 3 else 1.2, 1.0, min(max((f-.05)/.9, 0), 1) if k == 7 else 0.0 if u < 7 else 1.01)
            for ob_ in (o, n, c): ob_.color = col if ob_ is o else (0, 1.2, 1, col[3])
            n.hide_render = hide or not (k == 3 and f > .84 or 3.001 < u < 4.999 or k == 5 and f < .92); g.hide_render = hide or not (u > 4.001 or k == 4 and f >= .40); c.hide_render = hide or not (u > 5.001 or k == 5 and f >= .92)
        for o, x, y in s.fd: yy = (y+.50*t) % 3.44-1.9; o.location = (x, yy, -.02); o.color = (1.0-.10*max(yy, 0), 0, 0, 0); o.hide_render = yy > 1.56
        for d, x in zip(s.mv, s.x):
            f1 = f if k0 >= 0 else 0.0; z = die(f1, 3.6*BT) if k0 >= 0 else .74; Yk = lambda k: k*PI; d["sleeve"].location = (x, Yk(1), z); d["head"].location = (x, Yk(1), z+.665); d["ram"].location = (x, Yk(1), z+.72)
            stm = ss(f1, 0, .12)*(1-ss(f1, .72, 1.0)) if k0 >= 0 else 0
            for q in d["steam"]: q.color = (.80*stm, t*1.1, 0, 1); q.hide_render = stm < .02
            for q in d["mist"]: q.color = (.46, t*1.6, 0, 1)
            z = cutz(f1); act = .035 < f1 < .965; off = .10*(1-ss(f1, .0, .05))+.10*ss(f1, .955, 1.0); r = float(np.interp(z, [p[0] for p in PB], [p[1] for p in PB])) if z < .4985 else .031; d["tool"].location = (x, Yk(3)+r+off+.0002, z-.002); d["slide"].location = (x-.03, Yk(3)+.40, z+.01); d["chuck"].location = (x, Yk(3), 0); d["chuck"].rotation_euler = (0, 0, -2*math.pi*round(2.4*D)*ss(f1, .02, .99) if k0 >= 0 else 0)
            if d["chips"]:
                tip = np.array([x+.004, Yk(3)+r+.004, z+.002]); P_ = .46; tt = f1*D
                for j, c in enumerate(d["chips"]):
                    n_ = math.floor(tt/P_-j/9*9 % 9) if False else j; b0 = (math.floor(tt/P_)-j)*P_; a_ = tt-b0; on = b0 > .06*D and b0 < .92*D and a_ >= 0 and k0 == 3; c.hide_render = not on
                    if not on: c.location = (0, 0, -9); continue
                    zz = cutz(b0/D+min(a_, P_)/D); r2 = float(np.interp(min(zz, .498), [p[0] for p in PB], [p[1] for p in PB])); q0 = np.array([x+.004, Yk(3)+r2+.004, zz+.002]); rs_ = np.random.RandomState(int(b0/P_)+5); dr = np.array([.62+.2*rs_.randn(), .30+.2*rs_.randn(), .10]); dr /= np.linalg.norm(dr); gr = min(a_/P_, 1); fr = max(a_-P_, 0); v = np.array([.55+.25*rs_.randn(), .25+.25*rs_.randn(), .35]); loc = q0+dr*.0+v*fr+np.array([0, 0, -4.9*fr*fr]); c.location = loc; qd = Vector([float(v) for v in dr]).to_track_quat("Z", "Y").to_euler(); c.rotation_euler = (qd.x+fr*7*rs_.randn(), qd.y+fr*6*rs_.randn(), qd.z+a_*14); c.scale = (1.25, 1.25, max(.04, gr**.8)*1.25)
            z4 = 1.02-.964*ss(f1, .06, .367) if f1 < .42 else .056+.96*ss(f1, .45, .64); op = ss(f1, .385, .43)*(1-ss(f1, .80, .95)); d["ring"].location = (x, Yk(4), z4); d["ring"].hide_render = f1 >= .40 and k0 >= 0; d["hub4"].location = (x, Yk(4), z4+.115); d["hub4"].rotation_euler = (0, 0, .22*op)
            jr = .155-.0345*ss(f1, .60, .70)**.5+.0345*ss(f1, .80, .93)
            for q, a in d["jaws"]: q.location = (x+(jr)*math.cos(a), Yk(4)+(jr)*math.sin(a), .056)
            e5 = .50-.476*ss(f1, .05, .30) if f1 < .31 else .024*(1-((f1-.31)/.59)) if f1 < .90 else 0.0; tw = -2*math.pi*(4.2*(1-(1-min(max((f1-.31)/.59, 0), 1))**1.5)+.03*ss(f1, .895, .91)); up = ss(f1, .93, 1.0)*.5; d["cap"].location = (x, Yk(5), e5); d["cap"].rotation_euler = (0, 0, tw); d["cap"].hide_render = f1 >= .92 and k0 >= 0; d["hub5"].location = (x, Yk(5), e5+.640+up); d["hub5"].rotation_euler = (0, 0, tw)
            if k0 < 0: d["cap"].location = (x, Yk(5), .50); d["hub5"].location = (x, Yk(5), 1.14)
            of = .035*(1-ss(f1, .0, .05))+.035*ss(f1, .95, 1.0) if k0 >= 0 else .035; d["wheel"].location = (x, Yk(7)+.0716+.052+of, .3905); d["wheel"].rotation_euler = (0, 0, 2*math.pi*min(max((f1-.05)/.9, 0), 1)*.0716/.052); d["warm"].location = (x, Yk(7)+.0716+.052+.15+of, .437); d["pot"].location = (x+.02, Yk(7)+.24+of, .45)
        P, r = s.hero(t); q = lambda a, c: ss(t, bt(a), bt(c)); E_ = __import__("mathutils").Euler((-r, 0, 0)); Rm = E_.to_matrix(); off = Vector((0, -.24*(1-q(33.95, 34.32)), 1.15*(1-q(32.9, 34.0)))); rise = 1.5*q(39.85, 41.1); base = Vector(P)+off+Vector((0, 0, rise)); s.gp.location = base; s.gp.rotation_euler = E_; op = .036*(1-q(34.35, 34.62))+.034*q(39.45, 39.8)
        for j, sg in s.jw: j.location = (sg*op, 0, 0)
        s.led8.hide_render = not bt(34.6) < t < bt(39.45); w = base+Rm@Vector((0, -.235, .245)); s.mast.location = w+Vector((0, 0, 1.31)); s.mst2.location = w+Vector((.062, 0, .02)); [setattr(h, "location", w+Vector((-.055, sg*.022, 1.20))) for h, sg in zip(s.gh, (-1, 1))]
        bx, by, AX = s.box
        for i, (bar, y) in enumerate(s.bars): d = q(40.05+.25*i, 40.72+.25*i); e = t-bt(40.72+.25*i); bar.location = (bx, by+y, AX+.95*(1-d)**1.5+(.003*math.exp(-e/.05)*abs(math.sin(e*40)) if e > 0 else 0)); bar.rotation_euler = (0, .35*(1-d), 0); [setattr(o, "hide_render", t < bt(39.95+.25*i)) for o in (bar, *bar.children)]
        for i, (c, sg) in enumerate(s.clips): k = q(41.22+.16*(i//2)+.05*(i % 2), 41.34+.16*(i//2)+.05*(i % 2)); c.rotation_euler = (0, sg*(-1.05+(1.05+math.pi/2+.03)*k), 0)
        k = ss(t, bt(43.4), bt(46.0))**1.25; a = math.radians(97)*(1-k); e = t-bt(46.0); HW = .43; s.lid.location = (bx-HW-.01+(HW+.01)*math.cos(a), by, AX-.128+.262+.012+(HW+.01)*math.sin(a)+(.004*math.exp(-e/.05)*abs(math.sin(e*45)) if e > 0 else 0)); s.lid.rotation_euler = (0, -a, 0)
        u = min(max(t, 0), DUR); H, _ = s.hero(u); hk = sum(math.exp(-(t-q)/.11)*(t >= q) for q in HIT); j = np.array([wob(t*4, 1), wob(t*4, 2), wob(t*4, 3)])*.0012+np.array([wob(t, 4, .5), wob(t, 5, .5), wob(t, 6, .5)])*.006+np.array([0, wob(t*13, 7), wob(t*13, 8)])*.011*hk; H2 = np.array([H[0], H[1], H[2]*(.85+.15*ss(u, bt(37.5), bt(39)))]); e = H2+s.cp(u)+j; at = H2+s.cg(u); s.cam.location = e; s.cam.rotation_quaternion = (Vector(e)-Vector(at)).to_track_quat("Z", "Y") @ Quaternion((0, 0, 1), math.radians(float(s.cr(u)))); s.cam.data.lens = float(s.cl(u)); s.cam.data.dof.focus_distance = max(.12, float(np.linalg.norm(e-at))-.055)
        b = t/BT; end = 1-.97*ss(b, 44.0, 46.0); far = ss(b, 31.4, 32.6)*(1-ss(b, 33.2, 34.6)); s.top.data.energy = (46*ss(b, 37.5, 40.0)+110*ss(b, 43.2, 44.4))*(1-ss(b, 46.05, 46.9)); s.cam.data.dof.aperture_fstop = 2.8; s.cam.data.dof.aperture_fstop = 2.8+6*far+2.2*ss(b, 42, 44)
        for l, v, en in ((s.key, (-.70, .55, .75), 9*ss(b, 3.5, 9.0)*end), (s.rim, (-.50, -.95, .50), 9*ss(b, 9, 12.0)*end), (s.fil, (.78, -.62, .16), (.4+9.5*ss(b, 9.6, 12.4))*end)): L = at+np.array(v); l.location = L; l.rotation_euler = Vector(L-at).to_track_quat("Z", "Y").to_euler(); l.data.energy = en
        s.pop.data.energy = 90*hk
    def movers(s):
        L = [q[k] for q in s.pc for k in "ongcf"]+[o for o, *_ in s.fd]+[s.gp, s.mast, s.mst2, s.lid, s.cam, s.key, s.rim, s.fil]+s.gh+[j for j, _ in s.jw]+[q for q, _ in s.bars]+[c for c, _ in s.clips]
        for d in s.mv: L += [d[k] for k in ("head", "sleeve", "ram", "slide", "tool", "chuck", "hub4", "ring", "hub5", "cap", "wheel", "warm", "pot")]+d["chips"]+[q for q, _ in d["jaws"]]
        return L
def build(w, spp): sc = reset(w, int(round(w*0.41875/2))*2, spp, 3, 0.025); world((0.0030, 0.0036, 0.0052), 1.0); vl = sc.view_layers[0]; vl.use_pass_mist = True; ms = sc.world.mist_settings; ms.start = 1.0; ms.depth = 19.0; ms.falloff = "LINEAR"; return sc, Make()
if __name__ == "__main__":
    if sys.argv[1] == "test":
        import cv2; sc, s = build(int(os.environ.get("TW", "480")), 8); im = []
        for a in sys.argv[3:]: s.pose(bt(float(a))); p = f"{S_}/test/mk.exr"; shoot2(sc, p); E = rexr(p); q = (aces(hall(E["C"], next(v for k, v in E.items() if "Mist" in k).squeeze(), pos(bt(float(a)))*PI))[..., ::-1]**(1/2.2)*255).astype(np.uint8).copy(); cv2.putText(q, a, (6, 18), 0, .5, (255, 255, 255), 1, cv2.LINE_AA); im.append(q)
        while len(im) % 3: im.append(np.zeros_like(im[0]))
        cv2.imwrite(sys.argv[2], np.vstack([np.hstack(im[i:i+3]) for i in range(0, len(im), 3)]), [1, 92])
    else:
        A2 = dict(q.split("=") for q in sys.argv[2:] if "=" in q and q[0] != "["); st_ = int(A2.get("step", 2)); d = f"{S_}/take/{A2.get('out', 'a')}"; os.makedirs(d, exist_ok=True); sc, s = build(int(A2.get("w", 1536)), int(A2.get("spp", 8))); mv = s.movers(); hot = [int(round(q*24)) for q in HIT]
        FL = next((eval(q) for q in sys.argv[2:] if q[0] == "["), None) or [i for i in range(N) if i % st_ == 0 or i == N-1 or st_ <= 2 and (any(-4 <= i-h <= 9 for h in hot) or any(a_ <= i/16 <= b_ for a_, b_ in ((2.9, 4.5), (7.7, 9.3), (11.2, 12.9), (17.2, 20.3), (21.1, 23.7), (25.1, 26.9), (30.8, 43.8))))]      # 镜头挪得快的地方一格不落
        FL = [i for i in FL if i >= int(A2.get("from", 0))]; spp = int(A2.get("spp", 8)); print("要渲", len(FL), "格", flush=True)
        for i in FL:
            p = f"{d}/{i:04d}.exr"
            if os.path.exists(p): continue
            t = i/24; tt = time.time()
            for o in mv: o.animation_data_clear()
            R = []
            for u in (t-.5/48, t+.5/48): s.pose(u, False); R.append([(tuple(o.location), tuple(o.rotation_quaternion if o.rotation_mode == "QUATERNION" else o.rotation_euler)) for o in mv])
            s.pose(t); n_ = 0
            for o, a, b in zip(mv, *R):
                if max(abs(x-y) for x, y in zip(a[0]+a[1], b[0]+b[1])) < 1e-5 or abs(a[0][2]-b[0][2]) > 5: continue
                n_ += 1; w = "rotation_quaternion" if o.rotation_mode == "QUATERNION" else "rotation_euler"
                for f, v in ((9.75, a), (10.25, b)): o.location = v[0]; setattr(o, w, v[1]); o.keyframe_insert("location", frame=f); o.keyframe_insert(w, frame=f)
            sc.render.use_motion_blur = True; sc.render.motion_blur_shutter = .5; sc.frame_set(10); sc.cycles.seed = i; sc.cycles.samples = spp*2 if 609 <= i <= 650 else spp; t1 = time.time(); shoot2(sc, p); print("渲 a", i, N, "动", n_, "摆", round(t1-tt, 1), "渲", round(time.time()-t1, 1), flush=True)
