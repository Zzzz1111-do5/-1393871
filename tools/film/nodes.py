"""材质节点小工具 + 电影用材质（漆面 / 履带 / 橡胶 / 玻璃 / 沙地）"""
import bpy, os
SHEEN = 0.055
DUST = (0.47, 0.325, 0.195)          # 沙尘颜色（线性），和沙地一致

class NT:
    def __init__(s, tree): s.t = tree; s.L = tree.links.new
    def n(s, kind, **kw):
        nd = s.t.nodes.new(kind)
        for k, v in kw.items(): setattr(nd, k, v)
        return nd
    def _set(s, sock, v):
        if v is None: return
        if isinstance(v, bpy.types.NodeSocket): s.L(v, sock)
        else:
            if hasattr(sock.default_value, "__len__") and not hasattr(v, "__len__"): v = (v,)*len(sock.default_value)
            if hasattr(v, "__len__") and hasattr(sock.default_value, "__len__") and len(sock.default_value) == 4 and len(v) == 3: v = (*v, 1)
            sock.default_value = v
    def m(s, op, a, b=None, c=None, clamp=False):
        nd = s.n("ShaderNodeMath", operation=op, use_clamp=clamp)
        for i, v in enumerate((a, b, c)): s._set(nd.inputs[i], v) if v is not None else None
        return nd.outputs[0]
    def mul(s, a, b): return s.m("MULTIPLY", a, b)
    def add(s, a, b): return s.m("ADD", a, b)
    def ss(s, x, lo, hi, a=0.0, b=1.0):
        nd = s.n("ShaderNodeMapRange", interpolation_type="SMOOTHSTEP"); s._set(nd.inputs["Value"], x)
        nd.inputs["From Min"].default_value = lo; nd.inputs["From Max"].default_value = hi; nd.inputs["To Min"].default_value = a; nd.inputs["To Max"].default_value = b
        return nd.outputs["Result"]
    def mix(s, f, a, b, mode="MIX"):
        nd = s.n("ShaderNodeMix", data_type="RGBA", blend_type=mode); s._set(nd.inputs[0], f); s._set(nd.inputs[6], a); s._set(nd.inputs[7], b); return nd.outputs[2]
    def vm(s, op, a, b=None, scale=None):
        nd = s.n("ShaderNodeVectorMath", operation=op); s._set(nd.inputs[0], a)
        if b is not None: s._set(nd.inputs[1], b)
        if scale is not None: s._set(nd.inputs["Scale"], scale)
        return nd.outputs["Value"] if op in ("DOT_PRODUCT", "LENGTH", "DISTANCE") else nd.outputs[0]
    def sep(s, v): nd = s.n("ShaderNodeSeparateXYZ"); s.L(v, nd.inputs[0]); return nd.outputs
    def comb(s, x=0, y=0, z=0):
        nd = s.n("ShaderNodeCombineXYZ")
        for i, v in enumerate((x, y, z)): s._set(nd.inputs[i], v)
        return nd.outputs[0]
    def noise(s, vec, scale, detail=3, rough=0.55, dist=0.0):
        nd = s.n("ShaderNodeTexNoise"); s.L(vec, nd.inputs["Vector"]); nd.inputs["Scale"].default_value = scale; nd.inputs["Detail"].default_value = detail; nd.inputs["Roughness"].default_value = rough; nd.inputs["Distortion"].default_value = dist
        return nd.outputs[0]
    def img(s, image, vec=None, colorspace=None, interp="Linear", ext="REPEAT"):
        nd = s.n("ShaderNodeTexImage", interpolation=interp, extension=ext); nd.image = image
        if colorspace: image.colorspace_settings.name = colorspace
        if vec is not None: s.L(vec, nd.inputs[0])
        return nd
    def attr(s, name): return s.n("ShaderNodeAttribute", attribute_name=name)

def fresh(mat):
    try: mat.use_nodes = True
    except Exception: pass
    nt = mat.node_tree; nt.nodes.clear(); T = NT(nt)
    out = T.n("ShaderNodeOutputMaterial"); b = T.n("ShaderNodeBsdfPrincipled"); T.L(b.outputs[0], out.inputs["Surface"]); return T, b, out

def paint(mat, base_rgb=None, base_img=None, rough=0.6, metal=0.0, dust=0.6, wear=0.5, zlow=(0.15, 1.25), flat_dust=None, decal=None, bevel=0.010, spec=0.22, grime=0.5, star=None):
    """军车漆面：底色 + 掉漆的棱边 + 竖向污渍 + 积灰（下部、朝上的面多）"""
    T, b, out = fresh(mat); geo = T.n("ShaderNodeNewGeometry"); tc = T.n("ShaderNodeTexCoord"); O = tc.outputs["Object"]; P = T.sep(O); Nw = T.sep(geo.outputs["Normal"])
    if base_img is not None: col = T.img(base_img, tc.outputs["UV"]).outputs["Color"]
    else:
        rgb = T.n("ShaderNodeRGB"); rgb.outputs[0].default_value = (*base_rgb[:3], 1); col = rgb.outputs[0]
    n1 = T.noise(O, 1.7, 4, 0.6); n2 = T.noise(O, 34, 4, 0.65); n3 = T.noise(O, 7.5, 5, 0.62, 0.4)
    v = T.n("ShaderNodeHueSaturation"); T.L(col, v.inputs["Color"]); T.L(T.ss(n1, 0.3, 0.7, 0.86, 1.1), v.inputs["Value"]); v.inputs["Saturation"].default_value = 0.9; col = v.outputs[0]
    # 竖向污渍（雨痕、油渍）
    st = T.noise(T.comb(T.mul(P[0], 9.0), T.mul(P[1], 9.0), T.mul(P[2], 0.7)), 1.0, 3, 0.6)
    col = T.mix(T.mul(T.ss(st, 0.52, 0.75), 0.45*grime), col, (0.045, 0.038, 0.03))
    if decal is not None:    # 车号：按车体坐标投影到两侧，不另加悬空贴片
        im, (y0, z0, w, h) = decal; NX = T.sep(tc.outputs["Normal"])[0]     # 物体坐标系法线
        side = T.m("SIGN", NX); u = T.add(T.mul(T.mul(T.m("SUBTRACT", P[1], y0), side), 1.0/w), 0.5); vv = T.add(T.mul(T.m("SUBTRACT", P[2], z0), 1.0/h), 0.5)
        d = T.img(im, T.comb(u, vv, 0), ext="CLIP"); f = T.mul(T.mul(d.outputs["Alpha"], T.ss(T.m("ABSOLUTE", NX), 0.55, 0.7)), T.ss(n2, 0.26, 0.42, 0.25, 0.95)); col = T.mix(f, col, (0.72, 0.70, 0.64))
        if star is not None:    # 右侧军徽（原贴图右侧是镜像的黑影）
            im, (y0, z0, w) = star; d = T.img(im, T.comb(T.add(T.mul(T.m("SUBTRACT", P[1], y0), 1.0/w), 0.5), T.add(T.mul(T.m("SUBTRACT", P[2], z0), 1.0/w), 0.5), 0), ext="CLIP"); col = T.mix(T.mul(T.mul(d.outputs["Alpha"], T.ss(NX, 0.15, 0.3)), T.ss(n2, 0.22, 0.36, 0.55, 1.0)), col, d.outputs["Color"])
    N = geo.outputs["Normal"]; wm = None
    if bevel > 0:
        bv = T.n("ShaderNodeBevel", samples=3); bv.inputs["Radius"].default_value = bevel; G = geo.outputs["Normal"]
        e = T.m("SUBTRACT", 1.0, T.vm("DOT_PRODUCT", bv.outputs[0], G)); ok = T.ss(e, 0.42, 0.34); wm = T.mul(T.mul(T.mul(T.ss(e, 0.02, 0.12), ok), T.ss(n2, 0.46, 0.60)), wear)
        nx = T.n("ShaderNodeMix", data_type="VECTOR"); T.L(ok, nx.inputs[0]); T.L(G, nx.inputs[4]); T.L(bv.outputs[0], nx.inputs[5]); N = T.vm("NORMALIZE", nx.outputs[1])
        col = T.mix(wm, col, (0.16, 0.14, 0.12))
    # 积灰
    up = T.ss(Nw[2], 0.35, 0.95)
    if flat_dust is None: low = T.ss(P[2], zlow[1], zlow[0]); d = T.add(T.mul(low, 0.80), T.mul(up, 0.42))
    else: d = T.add(T.mul(up, 0.35), flat_dust)
    d = T.mul(T.mul(d, T.ss(n3, 0.28, 0.68, 0.45, 1.25)), dust); d = T.m("MINIMUM", T.add(d, T.mul(T.ss(n2, 0.45, 0.8), 0.10*dust)), 0.94)
    dc = T.mix(T.ss(n2, 0.3, 0.7), tuple(c*0.86 for c in DUST), tuple(min(1, c*1.1) for c in DUST)); col = T.mix(d, col, dc)
    T.L(col, b.inputs["Base Color"]); T.L(T.add(T.mul(d, 0.96-rough), T.ss(n3, 0.3, 0.7, rough-0.08, rough+0.07)), b.inputs["Roughness"])
    if wm is not None: T.L(T.add(T.mul(wm, 0.6), metal), b.inputs["Metallic"])
    else: b.inputs["Metallic"].default_value = metal
    b.inputs["Specular IOR Level"].default_value = spec
    bp = T.n("ShaderNodeBump"); bp.inputs["Strength"].default_value = 0.12; bp.inputs["Distance"].default_value = 0.004; T.L(T.add(n2, T.mul(d, 0.8)), bp.inputs["Height"]); T.L(N, bp.inputs["Normal"]); T.L(bp.outputs[0], b.inputs["Normal"])
    return T, b

def cheap(T, b, out, col):
    """只有镜头直接看到的点才算整套材质；反弹光只要平均颜色（画面看不出差别，沙地省一半时间）"""
    df = T.n("ShaderNodeBsdfDiffuse"); T._set(df.inputs["Color"], col); lp = T.n("ShaderNodeLightPath"); mx = T.n("ShaderNodeMixShader"); T.L(lp.outputs["Is Camera Ray"], mx.inputs[0]); T.L(df.outputs[0], mx.inputs[1]); T.L(b.outputs[0], mx.inputs[2]); T.L(mx.outputs[0], out.inputs["Surface"])
def cheapen():
    """给预制件里的车辆 / 飞机漆面补上同样的简化"""
    for m in bpy.data.materials:
        nt = m.node_tree
        if not nt or len(nt.nodes) < 20 or any(n.bl_idname in ("ShaderNodeLightPath", "ShaderNodeBsdfTransparent") for n in nt.nodes): continue
        b = next((n for n in nt.nodes if n.bl_idname == "ShaderNodeBsdfPrincipled"), None); out = next((n for n in nt.nodes if n.bl_idname == "ShaderNodeOutputMaterial" and n.inputs["Surface"].links), None)
        if b is None or out is None or out.inputs["Surface"].links[0].from_node != b or b.inputs["Alpha"].links or b.inputs["Alpha"].default_value < 1: continue
        im = next((n for n in nt.nodes if n.bl_idname == "ShaderNodeTexImage" and n.inputs[0].links and n.inputs[0].links[0].from_socket.name == "UV"), None); rgb = next((n for n in nt.nodes if n.bl_idname == "ShaderNodeRGB"), None); T = NT(nt); src = im.outputs["Color"] if im else rgb.outputs[0] if rgb else None
        if src is not None: cheap(T, b, out, T.mix(0.25, src, tuple(c*0.7 for c in DUST)))

def glass(mat, tint=(0.012, 0.02, 0.028), coat=1.0, rough=0.04):
    T, b, out = fresh(mat); b.inputs["Base Color"].default_value = (*tint, 1); b.inputs["Roughness"].default_value = rough; b.inputs["Coat Weight"].default_value = coat; b.inputs["Coat Roughness"].default_value = 0.02; b.inputs["Specular IOR Level"].default_value = 0.8
    b.inputs["Thin Film Thickness"].default_value = 380; b.inputs["Thin Film IOR"].default_value = 1.4
    return b

def sand(name, texdir, wet=None, tile=5.6, trail=0, tint=(1.0, 1.0, 1.0), rip=1.0):
    """沙地：扫描的风成沙纹（法线 + 位移）+ 细沙粒 + 大尺度色差 + 车辙（顶点属性 tr0.. 里存沿路径长度 / 横向偏移）"""
    mat = bpy.data.materials.new(name); T, b, out = fresh(mat); L = lambda n, k, cs, e="jpg": (lambda im: (setattr(im.colorspace_settings, "name", cs), im)[1])(bpy.data.images.load(f"{texdir}/{n}/{n}_{k}_4k.{e}", check_existing=True))
    geo = T.n("ShaderNodeNewGeometry"); W = geo.outputs["Position"]; cd = T.n("ShaderNodeCameraData").outputs["View Distance"]; near = T.ss(cd, 160, 12); mid = T.ss(cd, 900, 60)
    vA = T.sep(T.attr("nz").outputs["Vector"]); big, med, fin = vA[0], vA[1], vA[2]     # 地形里预先算好的三层噪声
    wa = T.attr("wp").outputs["Vector"]; wp = T.vm("ADD", W, wa)                        # 采样坐标轻微扭曲，看不出重复（z 分量存沙纹强度）
    def mp(v, sc, rot=0.0):
        nd = T.n("ShaderNodeMapping"); T.L(v, nd.inputs["Vector"]); nd.inputs["Scale"].default_value = (sc, sc, sc); nd.inputs["Rotation"].default_value = (0, 0, rot); return nd.outputs[0]
    def pk(n): im = bpy.data.images.load(os.environ["FILM"]+f"/assets/tread/{n}.png", check_existing=True); im.colorspace_settings.name = "Non-Color"; return im
    A = T.sep(T.img(pk("beach"), mp(wp, 1/tile, 1.5708)).outputs["Color"]); G = T.sep(T.img(pk("gravel"), mp(W, 1/1.9, 0.7)).outputs["Color"])      # 扫描图打包：法线 xy + 明暗
    c0 = tuple(c*t for c, t in zip((0.600, 0.395, 0.215), tint)); c1 = tuple(c*t for c, t in zip((0.470, 0.290, 0.150), tint))
    col = base = T.mix(T.ss(big, 0.32, 0.68), c1, c0); col = T.mix(T.mul(T.ss(med, 0.35, 0.7), 0.35), col, tuple(c*1.12 for c in c0))
    # 扫描图只取明暗起伏，色相由上面控制
    k = T.mul(T.m("MULTIPLY_ADD", A[2], 0.5, 0.65), T.m("MULTIPLY_ADD", T.m("MULTIPLY_ADD", G[2], 3.0, -1.0), T.mul(near, 0.30), 1.0)); col = T.vm("SCALE", col, scale=k)
    ripk = T.mul(T.sep(wa)[2], rip); trn = None
    if trail:   # 车辙：地形顶点里存最近那条路的（沿路长度、横向偏移、第几条路）和横向单位向量；印子的坡度、深浅来自 tread.py 的贴图；TRAILn 每帧更新，只显示车开过的部分
        a = T.sep(T.attr("trm").outputs["Vector"]); dv = T.sep(T.attr("trd").outputs["Vector"]); val = None
        for i in range(trail):
            v = T.n("ShaderNodeValue", name=f"TRAIL{i}"); v.outputs[0].default_value = -1e6
            if trail == 1: val = v.outputs[0]
            else: cmpk = T.m("COMPARE", a[2], float(i), 0.5); val = T.mul(cmpk, v.outputs[0]) if val is None else T.m("MULTIPLY_ADD", cmpk, v.outputs[0], val)
        im = bpy.data.images.load(os.environ["FILM"]+"/assets/tread/tread.png", check_existing=True); im.colorspace_settings.name = "Non-Color"; px = T.n("ShaderNodeValue", name="PXM"); px.outputs[0].default_value = 0.0005
        on = T.ss(T.m("SUBTRACT", val, a[0]), 0.0, 0.25); w = T.add(T.mul(T.m("ABSOLUTE", a[1]), 1/1.5), 0.5-1.36/1.5); q = T.sep(T.img(im, T.comb(T.mul(a[0], 1/9.984), T.m("MINIMUM", T.m("MAXIMUM", w, 0.003), 0.997), 0)).outputs["Color"])
        dark = T.m("MULTIPLY_ADD", q[2], -2.0, 1.0, clamp=True); lite = T.m("MULTIPLY_ADD", q[2], 2.0, -1.0, clamp=True); st = T.mul(on, 0.9)
        gu = T.mul(T.m("MULTIPLY_ADD", q[0], 3.0, -1.5), T.ss(T.mul(cd, px.outputs[0]), 0.085, 0.025)); gw = T.mul(T.m("MULTIPLY_ADD", q[1], 3.0, -1.5), T.m("SIGN", a[1]))
        trn = T.vm("SCALE", T.comb(T.mul(T.m("MULTIPLY_ADD", gu, dv[1], T.mul(gw, dv[0])), -1.0), T.m("MULTIPLY_ADD", gu, dv[0], T.mul(T.mul(gw, dv[1]), -1.0)), 0), scale=st)
        col = T.mix(T.mul(T.mul(dark, 0.34), on), col, tuple(c*0.55 for c in c1)); col = T.mix(T.mul(T.mul(lite, 0.27), on), col, tuple(c*1.15 for c in c0)); ripk = T.mul(ripk, T.m("MULTIPLY_ADD", T.mul(T.ss(dark, 0.05, 0.35), on), -0.9, 1.0))
    # 沙纹法线：贴图 u 朝世界 -Y、v 朝 +X，直接在世界系里叠加，不需要 UV / 切线
    ns = T.mul(T.mul(mid, 1.8), T.mul(T.ss(med, 0.3, 0.62, 0.35, 1.0), ripk)); ng = T.mul(near, 1.1); Ng = geo.outputs["Normal"]
    N = T.vm("ADD", Ng, T.comb(T.m("MULTIPLY_ADD", T.add(A[1], -0.5), ns, T.mul(T.add(G[0], -0.5), ng)), T.m("MULTIPLY_ADD", T.m("SUBTRACT", 0.5, A[0]), ns, T.mul(T.add(G[1], -0.5), ng)), 0))
    col = T.mix(T.ss(T.vm("DOT_PRODUCT", geo.outputs["Incoming"], Ng), 0.75, 0.0, 0.0, SHEEN), col, (1, 1, 1), "ADD")      # 斜着看时沙面有一层很淡的白
    if trn is not None: N = T.vm("ADD", N, trn)
    N = T.vm("NORMALIZE", N)
    T.L(col, b.inputs["Base Color"]); b.inputs["Roughness"].default_value = 0.93; b.inputs["Specular IOR Level"].default_value = 0.22; T.L(N, b.inputs["Normal"])
    cheap(T, b, out, T.vm("SCALE", base, scale=0.96))
    return mat
