"""材质：节点小工具（照 tools/film/nodes.py）+ 特写也经得起看的漆面"""
import bpy, os, sys
sys.path.insert(0, os.environ["W"]+"/tools/film")
from nodes import NT, fresh, glass
def load(p, cs): i = bpy.data.images.load(p, check_existing=True); i.colorspace_settings.name = cs; return i
DT = os.environ["S"]+"/tex/detail"
def box(T, img, vec, blend=0.25):
    n = T.n("ShaderNodeTexImage", projection="BOX", projection_blend=blend, interpolation="Linear"); n.image = img; T.L(vec, n.inputs[0]); return n
def surf(T, b, col, r, met, nrm, uvn=1.0, air=False, bump=1.0):
    """细一级的东西都在这里加：橘皮、铸造坑、划痕、落灰、积雪、湿、熏黑。车上的 dust / wet / snow / soot 是物体属性"""
    tc = T.n("ShaderNodeTexCoord"); O = tc.outputs["Object"]; geo = T.n("ShaderNodeNewGeometry"); at = lambda n: T.n("ShaderNodeAttribute", attribute_type="OBJECT", attribute_name=n).outputs["Fac"]; Nz = T.sep(geo.outputs["Normal"])[2]
    d1 = T.sep(box(T, load(DT+"/rgb.png", "Non-Color"), T.vm("SCALE", O, scale=2.0)).outputs["Color"]); d2 = T.sep(box(T, load(DT+"/rgb.png", "Non-Color"), T.vm("SCALE", O, scale=0.31)).outputs["Color"]); sm = box(T, load(DT+"/s.png", "Non-Color"), T.vm("SCALE", O, scale=1.1)).outputs["Color"]; h1, w1, g1 = d1[0], d1[1], d1[2]; h2, w2, g2 = d2[0], d2[1], d2[2]
    col = T.vm("SCALE", col, scale=T.add(0.80, T.mul(g2, 0.32))); wear = T.mul(T.mul(w1, T.ss(g2, 0.35, 0.75)), 0.25 if air else 0.75); col = T.mix(wear, col, (0.23, 0.22, 0.21))
    dust = at("dust"); k = T.mul(T.add(T.ss(Nz, 0.05, 0.95, 0.20, 1.0), T.ss(g2, 0.55, 0.95, 0, 0.35)), T.ss(g2, 0.10, 0.80, 0.25, 1.05)); k = T.m("MINIMUM", T.mul(T.mul(k, T.ss(g1, 0.05, 0.9, 0.55, 1.15)), dust), 0.93); col = T.mix(k, col, T.mix(g1, (0.27, 0.19, 0.12), (0.43, 0.31, 0.20)))
    snow = at("snow"); sk = T.mul(T.ss(T.add(Nz, T.mul(T.add(g2, -0.5), 0.8)), 0.42, 0.72), snow); sk = T.m("MINIMUM", T.add(sk, T.mul(T.ss(g1, 0.66, 0.85), T.mul(snow, 0.55))), 1.0); col = T.mix(sk, col, (0.78, 0.83, 0.90)); soot = at("soot"); col = T.mix(T.mul(soot, T.ss(g2, 0.0, 0.5, 0.65, 1.0)), col, (0.012, 0.011, 0.010)); wet = at("wet"); col = T.vm("SCALE", col, scale=T.m("MULTIPLY_ADD", wet, -0.45, 1.0)); T.L(col, b.inputs["Base Color"])
    r = T.add(r, T.mul(T.add(sm, -0.5), 0.42)); r = T.add(T.mul(r, T.m("SUBTRACT", 1.0, T.mul(wear, 0.45))), T.mul(T.add(k, sk), 0.30)); r = T.mul(r, T.m("MULTIPLY_ADD", wet, T.add(T.mul(g2, 0.5), -0.85), 1.0)); T.L(T.m("MAXIMUM", T.m("MINIMUM", r, 0.97), 0.08), b.inputs["Roughness"]); T.L(T.m("MAXIMUM", met, T.mul(wear, 0.8)), b.inputs["Metallic"]); b.inputs["Specular IOR Level"].default_value = 0.45
    hh = T.add(T.mul(h1, 1.0), T.add(T.mul(h2, 2.2), T.add(T.mul(k, 0.5), T.mul(sk, 3.0)))); bp = T.n("ShaderNodeBump"); bp.inputs["Strength"].default_value = (0.12 if air else 0.42)*bump; bp.inputs["Distance"].default_value = 0.004; T.L(hh, bp.inputs["Height"]); T.L(nrm, bp.inputs["Normal"]); T.L(bp.outputs[0], b.inputs["Normal"])
def hero(name, d, air=False):
    m = bpy.data.materials.new("P_"+name); T, b, out = fresh(m); uv = T.n("ShaderNodeTexCoord").outputs["UV"]; im = lambda k, cs: T.img(load(f"{d}/{k}.jpg", cs), uv); nm = T.n("ShaderNodeNormalMap"); T.L(im("n", "Non-Color").outputs["Color"], nm.inputs["Color"]); surf(T, b, im("c", "sRGB").outputs["Color"], T.sep(im("r", "Non-Color").outputs["Color"])[0], T.sep(im("m", "Non-Color").outputs["Color"])[0], nm.outputs[0], air=air); return m
def kitmat(name, d, tint=None):
    m = bpy.data.materials.new("K_"+name); T, b, out = fresh(m); uv = T.n("ShaderNodeTexCoord").outputs["UV"]; im = lambda k, cs: T.img(load(f"{d}/{k}.png", cs), uv); col = im("c", "sRGB").outputs["Color"]
    if tint is not None: col = T.mix(1.0, col, tuple(float(x) for x in tint), "MULTIPLY")
    nm = T.n("ShaderNodeNormalMap"); T.L(im("n", "Non-Color").outputs["Color"], nm.inputs["Color"]); surf(T, b, col, T.sep(im("r", "Non-Color").outputs["Color"])[0], T.sep(im("m", "Non-Color").outputs["Color"])[0], nm.outputs[0], bump=0.6); return m
