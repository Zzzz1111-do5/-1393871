# 全面大战场——宣传图 / 图标渲染（用户 11-29「我需要这个游戏的封面和一组图片」「要真的硬核又艺术又能凸显本游戏硬核工程量的封面」）
#   全用游戏里的真模型（models/veh、models/air 的 GLB），Blender Cycles 渲；字在 tools/promo/compose.py 里用 PIL 排
#   /opt/blender/blender -b --factory-startup -P tools/promo/promo_scene.py -- <镜头> <输出.png> [预览|成品] [宽] [高]
#   镜头：icon_real / icon_xray（图标：写实 / X 光两遍，compose 斜切拼）、hero（主视觉）、xray（工程透视）、apfsds（钢针脱壳）、
#         air（空战）、lineup（全家福）
#   单位：米（游戏模型是「格」，2.8 格 = 1 米，导入后整车缩 1/2.8）。Blender 里 +Y 是车头（GLB 的 −Z 朝前，导入后转成 +Y）
import bpy, bmesh, math, os, sys, json, random
from mathutils import Vector, Matrix, Euler
import numpy as np

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SHOT = ARGS[0] if len(ARGS) > 0 else "hero"
OUT = ARGS[1] if len(ARGS) > 1 else "/tmp/promo.png"
QUAL = ARGS[2] if len(ARGS) > 2 else "preview"
W = int(ARGS[3]) if len(ARGS) > 3 else 960
H = int(ARGS[4]) if len(ARGS) > 4 else 540
S = 1 / 2.8   # 格 → 米
random.seed(7)
np.random.seed(7)


# ---------------------------------------------------------------- 场景、渲染
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    cy = sc.cycles
    cy.device = "CPU"
    final = QUAL == "final"
    if QUAL == "frame":
        sc.render.engine = "BLENDER_WORKBENCH"
        sc.display.shading.light = "STUDIO"
        sc.display.shading.color_type = "TEXTURE"
    cy.samples = 110 if final else 24
    cy.use_adaptive_sampling = True
    cy.adaptive_threshold = 0.02 if final else 0.08
    cy.use_denoising = True
    try:
        cy.denoiser = "OPENIMAGEDENOISE"
    except Exception:
        pass
    cy.max_bounces, cy.diffuse_bounces, cy.glossy_bounces = 6, 3, 3
    cy.transmission_bounces, cy.volume_bounces, cy.transparent_max_bounces = 4, 1, 16
    cy.volume_step_rate = 1.5 if final else 4.0
    cy.volume_max_steps = 512
    cy.caustics_reflective = cy.caustics_refractive = False
    cy.blur_glossy = 1.0
    sc.render.resolution_x, sc.render.resolution_y = W, H
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = False
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_depth = "16"
    vs = sc.view_settings
    vs.view_transform = "AgX"
    for lk in ("AgX - Punchy", "Punchy", "AgX - Base Contrast", "None"):
        try:
            vs.look = lk
            break
        except Exception:
            pass
    vs.exposure = 0.0
    print("LOOK", vs.view_transform, vs.look)
    sc.render.threads_mode = "AUTO"
    return sc


def mat(name, base=(0.5, 0.5, 0.5), rough=0.5, metal=0.0, emit=None, estr=0.0, alpha=1.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*base, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1)
        b.inputs["Emission Strength"].default_value = estr
    if alpha < 1:
        b.inputs["Alpha"].default_value = alpha
    return m


def emit_mat(name, color, strength, blackbody=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs["Strength"].default_value = strength
    if blackbody:
        bb = nt.nodes.new("ShaderNodeBlackbody")
        bb.inputs["Temperature"].default_value = blackbody
        nt.links.new(bb.outputs[0], em.inputs["Color"])
    else:
        em.inputs["Color"].default_value = (*color, 1)
    nt.links.new(em.outputs[0], out.inputs["Surface"])
    return m


def link(ob, col=None):
    (col or bpy.context.scene.collection).objects.link(ob)
    return ob


# ---------------------------------------------------------------- 天空、太阳、雾
def sky(elev_deg=7.0, azim_deg=200.0, strength=0.55, dust=3.0, air=1.2, sun_str=3.2, sun_temp=3600, sun_size=1.2):
    sc = bpy.context.scene
    w = bpy.data.worlds.new("W")
    sc.world = w
    w.use_nodes = True
    nt = w.node_tree
    bg = nt.nodes["Background"]
    sk = nt.nodes.new("ShaderNodeTexSky")
    for stp in ("NISHITA", "SINGLE_SCATTERING", "MULTIPLE_SCATTERING"):   # Blender 5 改了名字
        try:
            sk.sky_type = stp
            break
        except Exception:
            pass
    sk.sun_elevation = math.radians(elev_deg)
    sk.sun_rotation = math.radians(azim_deg)
    sk.altitude = 900
    sk.air_density = air
    if hasattr(sk, "dust_density"):
        sk.dust_density = dust
    else:
        sk.aerosol_density = dust   # Blender 5
    sk.ozone_density = 1.0
    sk.sun_disc = True
    sk.sun_size = math.radians(1.6)
    sk.sun_intensity = 0.35
    nt.links.new(sk.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = strength
    # 太阳灯（阴影、轮廓光）：方向跟天空的太阳一致
    ld = bpy.data.lights.new("Sun", "SUN")
    ld.energy = sun_str
    ld.use_shadow = True
    ld.angle = math.radians(sun_size)
    bb = blackbody_rgb(sun_temp)
    ld.color = bb
    so = link(bpy.data.objects.new("Sun", ld))
    el, az = math.radians(elev_deg), math.radians(azim_deg)
    d = Vector((math.sin(az) * math.cos(el), math.cos(az) * math.cos(el), math.sin(el)))   # 指向太阳
    so.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    return so, d


def blackbody_rgb(t):
    # 近似：色温 → 线性 RGB（够给灯上色用）
    t = t / 100.0
    if t <= 66:
        r = 1.0
        g = max(0, min(1, (99.47 * math.log(t) - 161.12) / 255))
        b = 0 if t <= 19 else max(0, min(1, (138.52 * math.log(t - 10) - 305.04) / 255))
    else:
        r = max(0, min(1, 329.7 * ((t - 60) ** -0.1332) / 255))
        g = max(0, min(1, 288.1 * ((t - 60) ** -0.0755) / 255))
        b = 1.0
    return (r ** 2.2, g ** 2.2, b ** 2.2)


def mist(start=40, depth=900):
    sc = bpy.context.scene
    sc.world.mist_settings.start = start
    sc.world.mist_settings.depth = depth
    sc.world.mist_settings.falloff = "QUADRATIC"
    bpy.context.view_layer.use_pass_mist = True


# ---------------------------------------------------------------- 地形（numpy 自己算高度：车、坑、车辙都能贴到地面上）
def _hash(ix, iy, seed):
    h = (ix * 374761393 + iy * 668265263 + seed * 1442695041) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return (h ^ (h >> 16)) / 4294967295.0


def vnoise(x, y, seed=0):
    xi, yi = np.floor(x).astype(np.int64), np.floor(y).astype(np.int64)
    xf, yf = x - xi, y - yi
    u, v = xf * xf * (3 - 2 * xf), yf * yf * (3 - 2 * yf)
    a = _hashv(xi, yi, seed)
    b = _hashv(xi + 1, yi, seed)
    c = _hashv(xi, yi + 1, seed)
    d = _hashv(xi + 1, yi + 1, seed)
    return (a + (b - a) * u) * (1 - v) + (c + (d - c) * u) * v


def _hashv(ix, iy, seed):
    h = (ix * 374761393 + iy * 668265263 + seed * 1442695041) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((h ^ (h >> 16)) & 0xFFFFFFFF) / 4294967295.0


def fbm(x, y, oct=5, seed=0, lac=2.03, gain=0.5):
    s, a, f = 0.0, 1.0, 1.0
    for o in range(oct):
        s = s + a * (vnoise(x * f, y * f, seed + o * 17) * 2 - 1)
        f *= lac
        a *= gain
    return s


class Terrain:
    def __init__(self, size=2400.0, n=420, flat_r=60.0, hill_r=380.0, hill_amp=90.0, mtn_r=900.0, mtn_amp=380.0, craters=()):
        self.size, self.n = size, n
        self.flat_r, self.hill_r, self.hill_amp, self.mtn_r, self.mtn_amp = flat_r, hill_r, hill_amp, mtn_r, mtn_amp
        self.craters = list(craters)

    def h(self, x, y):
        x = np.asarray(x, dtype=np.float64)
        y = np.asarray(y, dtype=np.float64)
        r = np.sqrt(x * x + y * y)
        near = np.clip(r / 160.0, 0.25, 1.0)   # 镜头、车附近平一点（低机位的视线不被小土包挡住）
        z = near * (0.9 * fbm(x / 38.0, y / 38.0, 4, 3) + 0.25 * fbm(x / 9.0, y / 9.0, 3, 9))
        k = np.clip((r - self.flat_r) / (self.hill_r - self.flat_r), 0, 1)
        k = k * k * (3 - 2 * k)
        z = z + k * self.hill_amp * (0.55 + 0.45 * fbm(x / 260.0, y / 260.0, 5, 21))
        m = np.clip((r - self.mtn_r) / 700.0, 0, 1)
        ridge = 1 - np.abs(fbm(x / 620.0, y / 620.0, 4, 33, gain=0.45))
        z = z + m * self.mtn_amp * ridge ** 1.6
        for (cx, cy, cr, cd) in self.craters:
            d = np.sqrt((x - cx) ** 2 + (y - cy) ** 2) / cr
            bowl = np.where(d < 1, -cd * (1 - d * d), 0.0)
            rim = np.where((d > 0.8) & (d < 1.6), cd * 0.35 * np.cos((d - 1.2) / 0.4 * math.pi / 2) ** 2, 0.0)
            z = z + bowl + rim
        return z

    def build(self, material):
        n, size = self.n, self.size
        # 网格中间密、外面疏：坐标按 sinh 拉开（镜头近处 1 米多一格，远处几十米）
        t = np.linspace(-1, 1, n)
        g = np.sinh(t * 3.2) / np.sinh(3.2) * size / 2
        X, Y = np.meshgrid(g, g)
        Z = self.h(X, Y)
        verts = np.stack([X.ravel(), Y.ravel(), Z.ravel()], 1)
        faces = []
        for j in range(n - 1):
            for i in range(n - 1):
                a = j * n + i
                faces.append((a, a + 1, a + n + 1, a + n))
        me = bpy.data.meshes.new("Terrain")
        me.from_pydata(verts.tolist(), [], faces)
        me.update()
        for p in me.polygons:
            p.use_smooth = True
        ob = link(bpy.data.objects.new("Terrain", me))
        ob.data.materials.append(material)
        return ob

    def normal(self, x, y, e=1.2):
        dx = (self.h(x + e, y) - self.h(x - e, y)) / (2 * e)
        dy = (self.h(x, y + e) - self.h(x, y - e)) / (2 * e)
        v = Vector((-float(dx), -float(dy), 1.0))
        return v.normalized()


def snow_material(dirty=0.35):
    m = bpy.data.materials.new("Snow")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    tc = nt.nodes.new("ShaderNodeTexCoord")
    # 大块的明暗（风吹的雪壳、踩过的灰雪）
    n1 = nt.nodes.new("ShaderNodeTexNoise")
    n1.inputs["Scale"].default_value = 0.035
    n1.inputs["Detail"].default_value = 6
    n1.inputs["Roughness"].default_value = 0.6
    nt.links.new(tc.outputs["Object"], n1.inputs["Vector"])
    cr = nt.nodes.new("ShaderNodeValToRGB")
    cr.color_ramp.elements[0].position = 0.38
    cr.color_ramp.elements[0].color = (0.52, 0.56, 0.63, 1)
    cr.color_ramp.elements[1].position = 0.62
    cr.color_ramp.elements[1].color = (0.82, 0.87, 0.95, 1)
    nt.links.new(n1.outputs["Fac"], cr.inputs["Fac"])
    # 脏的地方（车压过、炮火翻出来的冻土）：另一层噪声，近处多
    n2 = nt.nodes.new("ShaderNodeTexNoise")
    n2.inputs["Scale"].default_value = 0.09
    n2.inputs["Detail"].default_value = 8
    nt.links.new(tc.outputs["Object"], n2.inputs["Vector"])
    cr2 = nt.nodes.new("ShaderNodeValToRGB")
    cr2.color_ramp.elements[0].position = 0.62 - dirty * 0.2
    cr2.color_ramp.elements[1].position = 0.70 - dirty * 0.2
    nt.links.new(n2.outputs["Fac"], cr2.inputs["Fac"])
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    nt.links.new(cr2.outputs["Color"], mix.inputs["Factor"])
    nt.links.new(cr.outputs["Color"], mix.inputs[6])
    mix.inputs[7].default_value = (0.16, 0.14, 0.13, 1)
    nt.links.new(mix.outputs[2], b.inputs["Base Color"])
    rr = nt.nodes.new("ShaderNodeMapRange")
    nt.links.new(cr2.outputs["Color"], rr.inputs["Value"])
    rr.inputs["To Min"].default_value = 0.58
    rr.inputs["To Max"].default_value = 0.42
    nt.links.new(rr.outputs["Result"], b.inputs["Roughness"])
    b.inputs["Subsurface Weight"].default_value = 0.08
    b.inputs["Subsurface Radius"].default_value = (0.3, 0.5, 0.9)
    b.inputs["Subsurface Scale"].default_value = 0.05
    # 细的凹凸 + 雪粒闪光
    n3 = nt.nodes.new("ShaderNodeTexNoise")
    n3.inputs["Scale"].default_value = 2.2
    n3.inputs["Detail"].default_value = 10
    nt.links.new(tc.outputs["Object"], n3.inputs["Vector"])
    wv = nt.nodes.new("ShaderNodeTexWave")
    wv.wave_type = "BANDS"
    wv.inputs["Scale"].default_value = 0.35
    wv.inputs["Distortion"].default_value = 9.0
    wv.inputs["Detail"].default_value = 4
    wv.inputs["Detail Scale"].default_value = 1.5
    nt.links.new(tc.outputs["Object"], wv.inputs["Vector"])
    hadd = nt.nodes.new("ShaderNodeMath")
    hadd.operation = "MULTIPLY_ADD"
    nt.links.new(wv.outputs["Fac"], hadd.inputs[0])
    hadd.inputs[1].default_value = 0.6
    nt.links.new(n3.outputs["Fac"], hadd.inputs[2])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.4
    bump.inputs["Distance"].default_value = 0.08
    nt.links.new(hadd.outputs[0], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    return m


# ---------------------------------------------------------------- 车、飞机（GLB 原模型）
def import_model(kind, key, hide_int=True):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(REPO, "models", kind, key + ".glb"))
    new = [o for o in bpy.data.objects if o not in before]
    root = link(bpy.data.objects.new("R_" + key, None))
    for o in new:
        if o.parent is None:
            o.parent = root
        if hide_int and "__Int" in o.name:
            o.hide_render = True
        if kind == "air" and ("__Gear" in o.name):   # 飞着的飞机：起落架收起（用户 11-29「j20起落架要收起来」）
            o.hide_render = True
    root.scale = (S, S, S)
    fix_unlit(new)
    return root, new


def fix_unlit(objs):
    # KHR_materials_unlit 的材质（勒克莱尔的迷彩）导进来是自发光、不吃光：换成普通的 Principled，贴图接底色
    done = set()
    for o in objs:
        if o.type != "MESH":
            continue
        for slot in o.material_slots:
            m = slot.material
            if not m or m.name in done or not m.use_nodes:
                continue
            done.add(m.name)
            nt = m.node_tree
            if any(n.type == "BSDF_PRINCIPLED" for n in nt.nodes):
                continue
            out = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None)
            if not out:
                continue
            tex = next((n for n in nt.nodes if n.type == "TEX_IMAGE"), None)
            rgb = next((n for n in nt.nodes if n.type == "RGB"), None)
            b = nt.nodes.new("ShaderNodeBsdfPrincipled")
            b.inputs["Roughness"].default_value = 0.72
            if tex:
                nt.links.new(tex.outputs["Color"], b.inputs["Base Color"])
            elif rgb:
                nt.links.new(rgb.outputs[0], b.inputs["Base Color"])
            else:
                for n in nt.nodes:
                    if n.type in ("EMISSION", "BACKGROUND") and not n.inputs["Color"].links:
                        b.inputs["Base Color"].default_value = n.inputs["Color"].default_value
                        break
            nt.links.new(b.outputs[0], out.inputs["Surface"])


def place(root, terr, x, y, yaw_deg, sink=0.0):
    n = terr.normal(x, y, 2.5) if terr else Vector((0, 0, 1))
    z = float(terr.h(x, y)) if terr else 0.0
    yaw = math.radians(yaw_deg)
    fwd = Vector((-math.sin(yaw), math.cos(yaw), 0))
    side = fwd.cross(n).normalized()
    fwd2 = n.cross(side).normalized()
    m = Matrix((side, fwd2, n)).transposed()
    root.matrix_world = Matrix.Translation((x, y, z - sink)) @ m.to_4x4() @ Matrix.Diagonal((S, S, S, 1))
    return root


def world_point(root, local_studs):
    return root.matrix_world @ Vector(local_studs)


def dirty_up(objs, amount=0.35):
    # 原模型的贴图太干净：底色乘一层泥灰（下半截更多），粗糙度抬一点，雪地里打过仗的样子
    done = set()
    for o in objs:
        if o.type != "MESH":
            continue
        for slot in o.material_slots:
            m = slot.material
            if not m or m.name in done or not m.use_nodes:
                continue
            done.add(m.name)
            nt = m.node_tree
            b = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
            if not b:
                continue
            src = b.inputs["Base Color"].links[0].from_socket if b.inputs["Base Color"].links else None
            tc = nt.nodes.new("ShaderNodeTexCoord")
            sep = nt.nodes.new("ShaderNodeSeparateXYZ")
            nt.links.new(tc.outputs["Generated"], sep.inputs[0])
            nz = nt.nodes.new("ShaderNodeTexNoise")
            nz.inputs["Scale"].default_value = 9
            nz.inputs["Detail"].default_value = 8
            nt.links.new(tc.outputs["Object"], nz.inputs["Vector"])
            low = nt.nodes.new("ShaderNodeMapRange")
            nt.links.new(sep.outputs["Z"], low.inputs["Value"])
            low.inputs["From Min"].default_value = 0.0
            low.inputs["From Max"].default_value = 0.45
            low.inputs["To Min"].default_value = amount * 1.6
            low.inputs["To Max"].default_value = amount * 0.35
            fac = nt.nodes.new("ShaderNodeMath")
            fac.operation = "MULTIPLY"
            nt.links.new(low.outputs["Result"], fac.inputs[0])
            nt.links.new(nz.outputs["Fac"], fac.inputs[1])
            mix = nt.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            nt.links.new(fac.outputs[0], mix.inputs["Factor"])
            if src:
                nt.links.new(src, mix.inputs[6])
            else:
                mix.inputs[6].default_value = b.inputs["Base Color"].default_value
            mix.inputs[7].default_value = (0.42, 0.38, 0.33, 1)
            nt.links.new(mix.outputs[2], b.inputs["Base Color"])
            r = b.inputs["Roughness"]
            if not r.links:
                r.default_value = max(r.default_value, 0.55)


# ---------------------------------------------------------------- 特效：烟、火、曳光、光
def volume_blob(name, loc, size, color=(0.06, 0.06, 0.065), density=2.0, noise_scale=2.2, detail=8, fire=0.0, fire_temp=1500,
                stretch=(1, 1, 1), rot=(0, 0, 0), rise=0.0, anis=0.2, falloff=1.0):
    bpy.ops.mesh.primitive_cube_add(size=2, location=loc)
    ob = bpy.context.active_object
    ob.name = name
    ob.scale = (size * stretch[0], size * stretch[1], size * stretch[2])
    ob.rotation_euler = rot
    m = bpy.data.materials.new(name + "_mat")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    pv = nt.nodes.new("ShaderNodeVolumePrincipled")
    pv.inputs["Color"].default_value = (*color, 1)
    pv.inputs["Anisotropy"].default_value = anis
    tc = nt.nodes.new("ShaderNodeTexCoord")
    # 往上走越来越散（rise：上半截的噪声尺度变大）
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(tc.outputs["Object"], sep.inputs[0])
    ln = nt.nodes.new("ShaderNodeVectorMath")
    ln.operation = "LENGTH"
    nt.links.new(tc.outputs["Object"], ln.inputs[0])
    fall = nt.nodes.new("ShaderNodeMapRange")
    fall.interpolation_type = "SMOOTHSTEP"
    nt.links.new(ln.outputs["Value"], fall.inputs["Value"])
    fall.inputs["From Min"].default_value = 0.25 * falloff
    fall.inputs["From Max"].default_value = 1.0
    fall.inputs["To Min"].default_value = 1.0
    fall.inputs["To Max"].default_value = 0.0
    nz = nt.nodes.new("ShaderNodeTexNoise")
    nz.inputs["Scale"].default_value = noise_scale
    nz.inputs["Detail"].default_value = detail
    nz.inputs["Roughness"].default_value = 0.62
    nz.inputs["Distortion"].default_value = 0.35
    nt.links.new(tc.outputs["Object"], nz.inputs["Vector"])
    sh = nt.nodes.new("ShaderNodeMapRange")
    nt.links.new(nz.outputs["Fac"], sh.inputs["Value"])
    sh.inputs["From Min"].default_value = 0.42
    sh.inputs["From Max"].default_value = 0.72
    mul = nt.nodes.new("ShaderNodeMath")
    mul.operation = "MULTIPLY"
    nt.links.new(sh.outputs["Result"], mul.inputs[0])
    nt.links.new(fall.outputs["Result"], mul.inputs[1])
    dm = nt.nodes.new("ShaderNodeMath")
    dm.operation = "MULTIPLY"
    nt.links.new(mul.outputs[0], dm.inputs[0])
    dm.inputs[1].default_value = density
    nt.links.new(dm.outputs[0], pv.inputs["Density"])
    if fire > 0:
        # 中间烧着：越靠中心、越浓的地方越亮（黑体 1100～1800 K）
        core = nt.nodes.new("ShaderNodeMapRange")
        nt.links.new(ln.outputs["Value"], core.inputs["Value"])
        core.inputs["From Min"].default_value = 0.05
        core.inputs["From Max"].default_value = 0.6
        core.inputs["To Min"].default_value = 1.0
        core.inputs["To Max"].default_value = 0.0
        fm = nt.nodes.new("ShaderNodeMath")
        fm.operation = "MULTIPLY"
        nt.links.new(core.outputs["Result"], fm.inputs[0])
        nt.links.new(mul.outputs[0], fm.inputs[1])
        fp = nt.nodes.new("ShaderNodeMath")
        fp.operation = "POWER"
        nt.links.new(fm.outputs[0], fp.inputs[0])
        fp.inputs[1].default_value = 1.6
        fs = nt.nodes.new("ShaderNodeMath")
        fs.operation = "MULTIPLY"
        nt.links.new(fp.outputs[0], fs.inputs[0])
        fs.inputs[1].default_value = fire
        nt.links.new(fs.outputs[0], pv.inputs["Emission Strength"])
        bb = nt.nodes.new("ShaderNodeBlackbody")
        bb.inputs["Temperature"].default_value = fire_temp
        nt.links.new(bb.outputs[0], pv.inputs["Emission Color"])
    nt.links.new(pv.outputs[0], out.inputs["Volume"])
    ob.data.materials.append(m)
    if QUAL == "frame":
        ob.hide_render = True
    return ob


def fireball(name, loc, radius, direction=None, temp=2200, strength=55, stretch=1.6, rough=0.5):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=5, radius=radius, location=loc)
    ob = bpy.context.active_object
    ob.name = name
    if direction is not None:
        q = Vector(direction).to_track_quat("Z", "Y")
        ob.rotation_euler = q.to_euler()
        ob.scale = (1, 1, stretch)
    tex = bpy.data.textures.new(name + "_tx", "CLOUDS")
    tex.noise_scale = radius * 0.55
    dmod = ob.modifiers.new("disp", "DISPLACE")
    dmod.texture = tex
    dmod.strength = radius * rough
    m = bpy.data.materials.new(name + "_mat")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission")
    bb = nt.nodes.new("ShaderNodeBlackbody")
    bb.inputs["Temperature"].default_value = temp
    lw = nt.nodes.new("ShaderNodeLayerWeight")
    lw.inputs["Blend"].default_value = 0.55
    ramp = nt.nodes.new("ShaderNodeMapRange")
    nt.links.new(lw.outputs["Facing"], ramp.inputs["Value"])
    ramp.inputs["To Min"].default_value = strength
    ramp.inputs["To Max"].default_value = strength * 0.12
    nt.links.new(ramp.outputs["Result"], em.inputs["Strength"])
    nt.links.new(bb.outputs[0], em.inputs["Color"])
    tr = nt.nodes.new("ShaderNodeBsdfTransparent")
    mix = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(lw.outputs["Facing"], mix.inputs["Fac"])
    nt.links.new(em.outputs[0], mix.inputs[1])
    nt.links.new(tr.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs["Surface"])
    ob.data.materials.append(m)
    ob.visible_shadow = False
    return ob


def point_light(loc, energy, color=(1.0, 0.55, 0.2), radius=1.0):
    ld = bpy.data.lights.new("PL", "POINT")
    ld.energy = energy
    ld.color = color
    ld.shadow_soft_size = radius
    ob = link(bpy.data.objects.new("PL", ld))
    ob.location = loc
    return ob


def tracer(name, a, b, radius=0.06, color=(1.0, 0.17, 0.12), strength=120):
    a, b = Vector(a), Vector(b)
    d = b - a
    bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=8, radius=1, location=(a + b) / 2)
    ob = bpy.context.active_object
    ob.name = name
    ob.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    ob.scale = (radius, radius, d.length / 2)
    ob.data.materials.append(emit_mat(name + "_m", color, strength))
    ob.visible_shadow = False
    return ob


def ground_scorch(terr, x, y, r, mat_):
    # 烧黑的一片：圆盘贴地（中间黑、边上淡，Alpha 由材质的径向渐变给）
    bpy.ops.mesh.primitive_circle_add(vertices=48, radius=r, fill_type="TRIFAN", location=(x, y, float(terr.h(x, y)) + 0.05))
    ob = bpy.context.active_object
    ob.data.materials.append(mat_)
    return ob


def scorch_material():
    m = bpy.data.materials.new("Scorch")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (0.03, 0.028, 0.026, 1)
    b.inputs["Roughness"].default_value = 0.9
    tc = nt.nodes.new("ShaderNodeTexCoord")
    ln = nt.nodes.new("ShaderNodeVectorMath")
    ln.operation = "LENGTH"
    nt.links.new(tc.outputs["Object"], ln.inputs[0])
    nz = nt.nodes.new("ShaderNodeTexNoise")
    nz.inputs["Scale"].default_value = 0.6
    nt.links.new(tc.outputs["Object"], nz.inputs["Vector"])
    add = nt.nodes.new("ShaderNodeMath")
    add.operation = "ADD"
    nt.links.new(ln.outputs["Value"], add.inputs[0])
    nt.links.new(nz.outputs["Fac"], add.inputs[1])
    rr = nt.nodes.new("ShaderNodeMapRange")
    rr.interpolation_type = "SMOOTHSTEP"
    nt.links.new(add.outputs[0], rr.inputs["Value"])
    rr.inputs["From Min"].default_value = 0.4
    rr.inputs["From Max"].default_value = 1.5
    rr.inputs["To Min"].default_value = 0.92
    rr.inputs["To Max"].default_value = 0.0
    nt.links.new(rr.outputs["Result"], b.inputs["Alpha"])
    m.blend_method = "HASHED" if hasattr(m, "blend_method") else None
    return m


# ---------------------------------------------------------------- 镜头、合成
def camera(loc, target, lens=35, fstop=None, focus=None, shift=(0, 0), sensor=36):
    cd = bpy.data.cameras.new("Cam")
    cd.lens = lens
    cd.sensor_width = sensor
    cd.shift_x, cd.shift_y = shift
    cd.clip_start, cd.clip_end = 0.1, 20000
    ob = link(bpy.data.objects.new("Cam", cd))
    ob.location = loc
    ob.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    if fstop:
        cd.dof.use_dof = True
        cd.dof.aperture_fstop = fstop
        cd.dof.focus_distance = focus or (Vector(target) - Vector(loc)).length
    bpy.context.scene.camera = ob
    bpy.context.view_layer.update()   # 不刷新的话 matrix_world 还是单位阵（后面按镜头朝向摆车会全错）
    return ob


def compositor(fog=(0.55, 0.6, 0.68), fog_amt=0.5, bloom=0.45, bloom_size=8):
    sc = bpy.context.scene
    if QUAL == "frame":
        return None
    sc.use_nodes = True
    nt = sc.node_tree
    nt.nodes.clear()
    rl = nt.nodes.new("CompositorNodeRLayers")
    comp = nt.nodes.new("CompositorNodeComposite")
    last = rl.outputs["Image"]
    if bpy.context.view_layer.use_pass_mist:
        mx = nt.nodes.new("CompositorNodeMixRGB")
        mx.blend_type = "MIX"
        mm = nt.nodes.new("CompositorNodeMath")
        mm.operation = "MULTIPLY"
        nt.links.new(rl.outputs["Mist"], mm.inputs[0])
        mm.inputs[1].default_value = fog_amt
        nt.links.new(mm.outputs[0], mx.inputs["Fac"])
        nt.links.new(last, mx.inputs[1])
        mx.inputs[2].default_value = (*fog, 1)
        last = mx.outputs["Image"]
    gl = nt.nodes.new("CompositorNodeGlare")
    try:
        gl.glare_type = "BLOOM"
    except Exception:
        gl.glare_type = "FOG_GLOW"
    gl.quality = "HIGH"
    gl.mix = -1 + bloom
    gl.threshold = 1.6
    gl.size = bloom_size
    nt.links.new(last, gl.inputs["Image"])
    nt.links.new(gl.outputs["Image"], comp.inputs["Image"])
    return nt


def sand_material():
    # 沙漠（12-03 宣传图「设计一张这样的宣传图」：游戏里阿哈加尔的沙丘，夕阳）：暖黄沙、大块明暗、风吹的沙纹
    m = bpy.data.materials.new("Sand")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    tc = nt.nodes.new("ShaderNodeTexCoord")
    n1 = nt.nodes.new("ShaderNodeTexNoise")
    n1.inputs["Scale"].default_value = 0.02
    n1.inputs["Detail"].default_value = 6
    nt.links.new(tc.outputs["Object"], n1.inputs["Vector"])
    cr = nt.nodes.new("ShaderNodeValToRGB")
    cr.color_ramp.elements[0].position = 0.35
    cr.color_ramp.elements[0].color = (0.42, 0.26, 0.12, 1)
    cr.color_ramp.elements[1].position = 0.68
    cr.color_ramp.elements[1].color = (0.62, 0.42, 0.21, 1)
    nt.links.new(n1.outputs["Fac"], cr.inputs["Fac"])
    nt.links.new(cr.outputs["Color"], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.92
    wv = nt.nodes.new("ShaderNodeTexWave")
    wv.wave_type = "BANDS"
    wv.inputs["Scale"].default_value = 0.9
    wv.inputs["Distortion"].default_value = 6.0
    wv.inputs["Detail"].default_value = 3
    nt.links.new(tc.outputs["Object"], wv.inputs["Vector"])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.12
    bump.inputs["Distance"].default_value = 0.04
    n2 = nt.nodes.new("ShaderNodeTexNoise")   # 沙纹别太规整：再叠一层噪声
    n2.inputs["Scale"].default_value = 0.6
    n2.inputs["Detail"].default_value = 4
    nt.links.new(tc.outputs["Object"], n2.inputs["Vector"])
    mh = nt.nodes.new("ShaderNodeMath")
    mh.operation = "MULTIPLY"
    nt.links.new(wv.outputs["Fac"], mh.inputs[0])
    nt.links.new(n2.outputs["Fac"], mh.inputs[1])
    nt.links.new(mh.outputs[0], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    return m


def model_extent(root, objs):
    # 模型在自己坐标里（格）的包围盒：(ymax 那一头的点, zmax)
    bpy.context.view_layer.update()
    inv = root.matrix_world.inverted()
    pts = [inv @ (o.matrix_world @ Vector(c)) for o in objs if o.type == "MESH" and not o.hide_render for c in o.bound_box]
    return (min(q.x for q in pts), max(q.x for q in pts), min(q.y for q in pts), max(q.y for q in pts), min(q.z for q in pts), max(q.z for q in pts))


def shot_desert():
    # 照用户发的游戏截图（夕阳沙漠：右边 99A 开炮、头顶歼-20、远处两架直-10、左边爆炸黑烟柱）摆一张宣传图
    sc = reset()
    terr = Terrain(size=6000, n=420, flat_r=90, hill_r=520, hill_amp=18, mtn_r=1500, mtn_amp=110, craters=())
    terr.build(sand_material())
    sky(elev_deg=3.2, azim_deg=-24, strength=0.5, dust=4.0, air=1.6, sun_str=4.2, sun_temp=3000, sun_size=1.4)
    try:
        mist(30, 900)
    except Exception:
        pass
    cz = float(terr.h(0, 0))
    cam = camera(Vector((0, 0, cz + 1.25)), Vector((0, 100, cz + 6.0)), lens=30)
    fwd = (cam.matrix_world.to_3x3() @ Vector((0, 0, -1)))
    left = (cam.matrix_world.to_3x3() @ Vector((-1, 0, 0)))
    # 99A：画面右边、近，炮口朝画面左、略朝前
    p = screen_ground(cam, terr, 0.75, 0.665)
    tc = (cam.matrix_world.translation - p)
    tc.z = 0
    tc.normalize()
    lf = Vector((left.x, left.y, 0)).normalized()
    d = (lf * 0.80 + tc * 0.60).normalized()   # 3/4 前侧：炮口朝画面左、车头略朝镜头
    tk, tko = import_model("veh", "ztz99a2")
    place(tk, terr, p.x, p.y, yaw_towards(d.x, d.y))
    dirty_up(tko, 0.3)
    x0, x1, y0, y1, z0, z1 = model_extent(tk, tko)
    tank_fire(tk, (0.0, y1, z1 * 0.78), (0.0, y1 + 30, z1 * 0.78), scale=0.55, light=1600, smoke=False)
    volume_blob("MzDust", world_point(tk, (0.0, y1 - 2, 0.4)), 1.6, color=(0.5, 0.38, 0.26), density=0.25, noise_scale=1.6,
                stretch=(2.0, 1.6, 0.4))   # 炮口冲击波掀起的一点沙尘（贴地、淡）
    # 左边远处：爆炸 + 黑烟柱
    pe = screen_ground_at(cam, terr, 0.21, 420)
    fireball("FarBoom", pe + Vector((0, 0, 3)), 4.0, None, temp=1900, strength=9, rough=0.7)
    for k in range(7):   # 一根连着的黑烟柱：越往上越粗、越淡、往右飘
        h = 8 + k * 11
        volume_blob("Smoke%d" % k, pe + Vector((k * 2.0, 0, h)), 9 + k * 2.4, color=(0.05, 0.045, 0.04), density=2.2 - k * 0.22,
                    noise_scale=1.2, stretch=(0.75, 0.75, 1.1))
    # 天上：歼-20 从右往左俯冲、压坡度
    jp = screen_point(cam, 0.60, 0.21, 95.0)   # 左上留给标题
    jet("j20", jp, yaw_towards(left.x, left.y) + 25, bank_deg=-35, pitch_deg=-8)
    # 远处两架直-10，低空
    for (u, v, dep, k) in ((0.27, 0.42, 150.0, 0), (0.35, 0.425, 175.0, 1)):
        hp = screen_point(cam, u, v, dep)
        hr, ho = import_model("air", "z10")
        hr.location = hp
        hr.rotation_euler = Euler((math.radians(-6), math.radians(4 if k else -5), math.radians(yaw_towards(-left.x, -left.y) + 15)), "YXZ")
    bpy.context.scene.view_settings.exposure = -0.2
    fill_light(cam, 0.45, color=(1.0, 0.78, 0.6))
    try:
        compositor(fog=(0.78, 0.55, 0.36), fog_amt=0.55, bloom=0.4, bloom_size=8)
    except Exception as e:
        print("compositor skipped:", e)
    render(OUT)


def render(path):
    if os.environ.get("PROMO_DEBUG"):
        exec(open(os.environ["PROMO_DEBUG"]).read(), {"__name__": "dbg"})
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def project(points):
    # 三维点 → 画面坐标（0～1，左上角原点），compose.py 画引线、标名字用
    from bpy_extras.object_utils import world_to_camera_view
    sc = bpy.context.scene
    out = []
    for p in points:
        v = world_to_camera_view(sc, sc.camera, Vector(p))
        out.append((v.x, 1 - v.y, v.z))
    return out


# ---------------------------------------------------------------- 按画面位置摆东西（先架镜头，再说「画面哪儿、多远」）
def screen_dir(cam, u, v):
    sc = bpy.context.scene
    bpy.context.view_layer.update()
    tr, br, bl, tl = cam.data.view_frame(scene=sc)
    p = tl.lerp(tr, u).lerp(bl.lerp(br, u), v)
    return cam.matrix_world.translation.copy(), (cam.matrix_world.to_3x3() @ p).normalized()


def screen_point(cam, u, v, depth):
    o, d = screen_dir(cam, u, v)
    # depth：沿镜头朝向的距离（不是沿射线）
    fwd = cam.matrix_world.to_3x3() @ Vector((0, 0, -1))
    t = depth / max(1e-6, d.dot(fwd))
    return o + d * t


def screen_ground(cam, terr, u, v, depth=None):
    # 画面 (u, v) 那条视线打到地面的点（往前一步步走，过了地面再二分）；depth 不用
    o, d = screen_dir(cam, u, v)
    t0, t1 = 0.5, None
    t = 0.5
    while t < 8000:
        p = o + d * t
        if p.z <= float(terr.h(p.x, p.y)):
            t1 = t
            break
        t0 = t
        t *= 1.04
    if t1 is None:
        p = o + d * 8000
        p.z = float(terr.h(p.x, p.y))
        return p
    for _ in range(30):
        tm = (t0 + t1) / 2
        p = o + d * tm
        if p.z <= float(terr.h(p.x, p.y)):
            t1 = tm
        else:
            t0 = tm
    p = o + d * t1
    p.z = float(terr.h(p.x, p.y))
    return p


def screen_ground_at(cam, terr, u, dist):
    # 画面横向 u 那个方向、离镜头 dist 米（水平距离）的地面点（地平线附近的东西用这个：按 v 找交点会打到几公里外）
    o, d = screen_dir(cam, u, 0.5)
    h = Vector((d.x, d.y, 0)).normalized()
    p = o + h * dist
    p.z = float(terr.h(p.x, p.y))
    return p


def yaw_towards(dx, dy):
    # 车头（+Y）转到 (dx, dy) 方向要的偏航角（度）
    return math.degrees(math.atan2(-dx, dy))


def tank_fire(root, muzzle_local, far_local, scale=1.0, light=1300, smoke=True):
    # 炮口：一小团很亮的火（不拉长成火柱）+ 外面一圈橙火，外面是灰褐色的炮口烟（不发光：上一版烟也发光，糊成半个画面的大火团）、
    #   炮口下面被冲击波掀起来的雪尘
    muz = world_point(root, muzzle_local)
    gdir = (world_point(root, far_local) - muz).normalized()
    fireball("MzCore", muz + gdir * 0.55 * scale, 0.26 * scale, gdir, temp=3200, strength=26, stretch=2.4, rough=0.35)
    fireball("MzOuter", muz + gdir * 1.25 * scale, 0.5 * scale, gdir, temp=2100, strength=5.0, stretch=1.9, rough=0.65)
    if smoke:
        volume_blob("MzSmoke", muz + gdir * 2.6 * scale + Vector((0, 0, 0.25)), 1.7 * scale, color=(0.42, 0.4, 0.38), density=1.3,
                    noise_scale=1.9, stretch=(1.25, 1.5, 0.85))
        volume_blob("MzSnow", muz + gdir * 2.0 * scale + Vector((0, 0, -2.6)), 2.6 * scale, color=(0.82, 0.84, 0.88), density=0.32,
                    noise_scale=1.3, stretch=(2.0, 1.8, 0.5))
    point_light(muz + gdir * 1.3 * scale, light, (1.0, 0.5, 0.16), 0.8)
    return muz, gdir


def burning_wreck(terr, key, x, y, yaw, smoke_h=60, toss=(6, -3, 2)):
    wk, wko = import_model("veh", key)
    place(wk, terr, x, y, yaw, sink=0.35)
    dirty_up(wko, 1.0)
    # 炮塔掀飞：炮塔、炮、武器站绕座圈中心翻过去，落在车旁边
    bpy.context.view_layer.update()
    tur = [o for o in wko if o.type == "MESH" and ("__Turret" in o.name or "__Gun" in o.name or "__Rws" in o.name)]
    if tur:
        pts = [o.matrix_world @ Vector(c) for o in tur for c in o.bound_box]
        piv = Vector((sum(p.x for p in pts) / len(pts), sum(p.y for p in pts) / len(pts), min(p.z for p in pts)))
        hinge = link(bpy.data.objects.new("TurretHinge", None))
        hinge.location = piv
        bpy.context.view_layer.update()
        for o in tur:
            mw = o.matrix_world.copy()
            o.parent = hinge
            o.matrix_world = mw
        hinge.location = piv + Vector(toss) * S * 1.4
        hinge.rotation_euler = (0.6, -0.35, 0.8)
    p = Vector((x, y, float(terr.h(x, y))))
    volume_blob("WkFire", p + Vector((0, 0, 2.8)), 4.2, color=(0.05, 0.045, 0.04), density=4, noise_scale=1.5, fire=7, fire_temp=1400)
    volume_blob("WkSmoke", p + Vector((smoke_h * 0.12, 2, smoke_h * 0.32)), smoke_h * 0.2, color=(0.03, 0.03, 0.031), density=2.0, noise_scale=1.2,
                stretch=(0.55, 0.55, 1.7), rot=(0.0, 0.38, 0))
    volume_blob("WkPlume", p + Vector((smoke_h * 0.55, smoke_h * 0.1, smoke_h * 0.62)), smoke_h * 0.3, color=(0.04, 0.04, 0.042), density=0.9,
                noise_scale=0.9, stretch=(1.7, 1.0, 0.5), rot=(0, 0.2, 0.1))
    point_light(p + Vector((0, 0, 3)), 7000, (1.0, 0.45, 0.12), 3)
    return wk


def jet(key, loc, heading_deg, bank_deg=-25, pitch_deg=6, ab=True):
    jr, jo = import_model("air", key)
    jr.location = loc
    jr.rotation_euler = Euler((math.radians(pitch_deg), math.radians(bank_deg), math.radians(heading_deg)), "YXZ")
    bpy.context.view_layer.update()
    if ab:
        back = jr.matrix_world.to_3x3() @ Vector((0, -1, 0))
        # 尾喷口：模型包围盒最后面那一截的中心
        ys = []
        for o in jo:
            if o.type == "MESH":
                for c in o.bound_box:
                    ys.append((jr.matrix_world.inverted() @ (o.matrix_world @ Vector(c))))
        if ys:
            ymin = min(v.y for v in ys)
            tail = jr.matrix_world @ Vector((0, ymin, sum(v.z for v in ys) / len(ys)))
            for k, (r, st, t) in enumerate(((0.32, 22, 3000), (0.55, 6, 2200))):
                fireball("AB", tail + back * (1.0 + k * 1.5), r, back, temp=t, strength=st, stretch=3.2)
    return jr


def battlefield(cam_loc, cam_target, lens, aspect_w, aspect_h):
    sc = reset()
    terr = Terrain(size=5200, n=440, flat_r=70, hill_r=460, hill_amp=55, mtn_r=1100, mtn_amp=330, craters=())
    terr.build(snow_material(0.3))
    sky(elev_deg=6.0, azim_deg=-38, strength=0.2, dust=3.0, air=1.3, sun_str=3.4, sun_temp=3700)
    mist(40, 1300)
    cz = float(terr.h(cam_loc[0], cam_loc[1]))
    cam = camera(Vector((cam_loc[0], cam_loc[1], cz + cam_loc[2])), Vector(cam_target), lens=lens, fstop=None)
    return terr, cam


def shot_hero():
    terr, cam = battlefield((0, 0, 1.35), (0, 100, 3.5), 24, 16, 9)
    fwd = (cam.matrix_world.to_3x3() @ Vector((0, 0, -1)))
    left = (cam.matrix_world.to_3x3() @ Vector((-1, 0, 0)))
    # 主角 T-90M：画面右下、11 米，炮朝画面左、略朝镜头
    p = screen_ground(cam, terr, 0.66, 0.69)
    tc = (cam.matrix_world.translation - p)
    tc.z = 0
    tc.normalize()
    lf = Vector((left.x, left.y, 0)).normalized()
    lf = (lf - tc * lf.dot(tc)).normalized()
    d = tc * math.cos(math.radians(42)) + lf * math.sin(math.radians(42))   # 车头离「看镜头」偏 58°，往画面左边：3/4 前侧
    t90, t90o = import_model("veh", "t90m")
    place(t90, terr, p.x, p.y, yaw_towards(d.x, d.y))
    dirty_up(t90o, 0.45)
    tank_fire(t90, (-0.07, 16.05, 5.27), (-0.07, 30.0, 5.27), scale=1.0)   # 模型坐标（格）：X 右、Y 前、Z 上
    # BMPT：画面左、34 米，红色曳光打向更远的左边
    pb = screen_ground(cam, terr, 0.36, 0.566)
    tgt = screen_ground(cam, terr, 0.02, 0.543) + Vector((0, 0, 1.0))
    bm, bmo = import_model("veh", "bmpt")
    v = tgt - pb
    place(bm, terr, pb.x, pb.y, yaw_towards(v.x, v.y) + 8)
    dirty_up(bmo, 0.35)
    for g in (-0.44, 0.46):   # 两门 2A42 的炮口（模型坐标，格）
        m0 = world_point(bm, (g, 4.95, 6.5))
        dd = (tgt - m0).normalized()
        for k in range(5):
            s0 = m0 + dd * (6 + k * 23 + random.uniform(-3, 3))
            tracer("Tr", s0, s0 + dd * 12.0, radius=0.075, strength=40)
        fireball("BmMz", m0 + dd * 0.4, 0.4, dd, temp=2500, strength=12, stretch=2.2)
    for k in range(6):
        q = tgt + Vector((random.uniform(-7, 7), random.uniform(-5, 5), 0))
        q.z = float(terr.h(q.x, q.y))
        volume_blob("Dust", q + Vector((0, 0, 2.6)), 3.0, color=(0.6, 0.56, 0.52), density=1.6, noise_scale=1.6, stretch=(1, 1, 1.4))
    fireball("Hit", tgt + Vector((0, 0, 0.5)), 1.4, None, temp=2200, strength=8)
    # 中间远处：炮塔掀掉的 M1A2，黑烟柱冲上天（逆光的剪影）
    pw = screen_ground(cam, terr, 0.47, 0.542)
    burning_wreck(terr, "m1a2dc", pw.x, pw.y, 150, smoke_h=95)
    # 右边更远：一团爆炸
    pe = screen_ground(cam, terr, 0.965, 0.533)
    fireball("FarBoom", pe + Vector((0, 0, 5)), 4.5, None, temp=1800, strength=4, rough=0.8)
    volume_blob("FarSmoke", pe + Vector((8, 0, 26)), 14, color=(0.05, 0.05, 0.05), density=1.1, noise_scale=1.0, stretch=(0.8, 0.8, 1.9), rot=(0, 0.3, 0))
    # 天上：两架歼-20 从右往左、开加力
    for (u, vv, dep) in ((0.60, 0.17, 115.0), (0.73, 0.10, 135.0)):
        jp = screen_point(cam, u, vv, dep)
        jet("j20", jp, yaw_towards(left.x, left.y) + 12, bank_deg=-22)
    if QUAL == "frame":
        for o in bpy.data.objects:
            if o.type in ("EMPTY",) and o.name.startswith("R_") or o.name.split('.')[0] in ("MzCore", "Hit", "FarBoom", "AB", "WkFire", "TurretHinge"):
                print("POS", o.name, tuple(round(c, 1) for c in o.matrix_world.translation))
    camera_dof(cam, 12.0, 5.6)
    bpy.context.scene.view_settings.exposure = -0.4
    fill_light(cam, 0.55)
    snowfall(cam, n=900)
    compositor(fog=(0.44, 0.43, 0.46), fog_amt=0.4, bloom=0.3, bloom_size=8)
    render(OUT)


def ruts(terr, root, gauge_m, length_m, width=0.62):
    m = bpy.data.materials.new("Rut")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    tc = nt.nodes.new("ShaderNodeTexCoord")
    nz = nt.nodes.new("ShaderNodeTexNoise")
    nz.inputs["Scale"].default_value = 3.0
    nz.inputs["Detail"].default_value = 8
    nt.links.new(tc.outputs["Object"], nz.inputs["Vector"])
    cr = nt.nodes.new("ShaderNodeValToRGB")
    cr.color_ramp.elements[0].color = (0.16, 0.15, 0.15, 1)
    cr.color_ramp.elements[1].color = (0.46, 0.48, 0.52, 1)
    nt.links.new(nz.outputs["Fac"], cr.inputs["Fac"])
    nt.links.new(cr.outputs["Color"], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.85
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.6
    nt.links.new(nz.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    mw = root.matrix_world
    fwd = (mw.to_3x3() @ Vector((0, 1, 0)))
    fwd.z = 0
    fwd.normalize()
    side = Vector((fwd.y, -fwd.x, 0))
    c0 = mw.translation - fwd * 3.6
    for sg in (-1, 1):
        verts, faces = [], []
        steps = 60
        for i in range(steps + 1):
            t = i / steps
            bend = side * (math.sin(t * 2.2) * 2.5 * t)
            c = c0 - fwd * (length_m * t) + bend + side * sg * gauge_m / 2
            for e in (-1, 1):
                q = c + side * e * width / 2
                verts.append((q.x, q.y, float(terr.h(q.x, q.y)) + 0.02))
            if i > 0:
                a = (i - 1) * 2
                faces.append((a, a + 1, a + 3, a + 2))
        me = bpy.data.meshes.new("Rut")
        me.from_pydata(verts, [], faces)
        ob = link(bpy.data.objects.new("Rut", me))
        ob.data.materials.append(m)


def fill_light(cam, strength=0.5, color=(0.62, 0.74, 1.0)):
    # 从镜头这边来的一道很弱的冷光（天光），逆光、侧光时车身暗面的细节提出来；不投影
    ld = bpy.data.lights.new("Fill", "SUN")
    ld.energy = strength
    ld.color = color
    ld.angle = math.radians(25)
    ob = link(bpy.data.objects.new("Fill", ld))
    fwd = cam.matrix_world.to_3x3() @ Vector((0, 0, -1))
    d = (fwd + Vector((0, 0, -0.35))).normalized()
    ob.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    ld.use_shadow = False
    return ob


def snowfall(cam, n=900, near=2.5, far=60.0):
    if QUAL == "frame":
        return
    me = bpy.data.meshes.new("SnowPts")
    pts = []
    for _ in range(n):
        u, v = random.random(), random.random()
        dep = near + (far - near) * random.random() ** 1.7
        pts.append(tuple(screen_point(cam, u, v, dep)))
    me.from_pydata(pts, [], [])
    ob = link(bpy.data.objects.new("Snowfall", me))
    gn = ob.modifiers.new("inst", "NODES")
    ng = bpy.data.node_groups.new("SnowInst", "GeometryNodeTree")
    ng.interface.new_socket("Geometry", in_out="INPUT", socket_type="NodeSocketGeometry")
    ng.interface.new_socket("Geometry", in_out="OUTPUT", socket_type="NodeSocketGeometry")
    gi = ng.nodes.new("NodeGroupInput")
    go = ng.nodes.new("NodeGroupOutput")
    ico = ng.nodes.new("GeometryNodeMeshIcoSphere")
    ico.inputs["Radius"].default_value = 0.0055
    ico.inputs["Subdivisions"].default_value = 1
    rv = ng.nodes.new("FunctionNodeRandomValue")
    rv.inputs[2].default_value = 0.6
    rv.inputs[3].default_value = 1.8
    iop = ng.nodes.new("GeometryNodeInstanceOnPoints")
    sm = ng.nodes.new("GeometryNodeSetMaterial")
    ng.links.new(gi.outputs[0], iop.inputs["Points"])
    ng.links.new(ico.outputs["Mesh"], iop.inputs["Instance"])
    ng.links.new(rv.outputs[1], iop.inputs["Scale"])
    ng.links.new(iop.outputs[0], sm.inputs["Geometry"])
    ng.links.new(sm.outputs[0], go.inputs[0])
    sm.inputs["Material"].default_value = mat("SnowFlake", (0.95, 0.96, 1.0), 0.4, emit=(0.9, 0.92, 1.0), estr=0.25)
    gn.node_group = ng
    ob.visible_shadow = False
    return ob


def camera_dof(cam, focus, fstop):
    if QUAL == "frame":
        return
    cam.data.dof.use_dof = True
    cam.data.dof.focus_distance = focus
    cam.data.dof.aperture_fstop = fstop


# ---------------------------------------------------------------- X 光（游戏里 X 透视那一套颜色：XrayOwn.lua 的 KIND 色）
GAMECOL = {"ammo": (236, 62, 196), "engine": (46, 156, 255), "crew": (160, 188, 136), "fuel": (114, 130, 98),
           "trans": (122, 134, 150), "optics": (96, 170, 180)}


def lin(c):
    return tuple((v / 255.0) ** 2.2 for v in c)


def ghost_mat(color=(0.30, 0.74, 1.0), edge=2.6, face=0.015, blend=0.32):
    m = bpy.data.materials.new("Ghost")
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    lw = nt.nodes.new("ShaderNodeLayerWeight")
    lw.inputs["Blend"].default_value = blend
    pw = nt.nodes.new("ShaderNodeMath")
    pw.operation = "POWER"
    nt.links.new(lw.outputs["Facing"], pw.inputs[0])
    pw.inputs[1].default_value = 2.2
    st = nt.nodes.new("ShaderNodeMath")
    st.operation = "MULTIPLY_ADD"
    nt.links.new(pw.outputs[0], st.inputs[0])
    st.inputs[1].default_value = edge
    st.inputs[2].default_value = face
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs["Color"].default_value = (*color, 1)
    nt.links.new(st.outputs[0], em.inputs["Strength"])
    al = nt.nodes.new("ShaderNodeMath")
    al.operation = "MULTIPLY_ADD"
    al.use_clamp = True
    nt.links.new(pw.outputs[0], al.inputs[0])
    al.inputs[1].default_value = 0.9
    al.inputs[2].default_value = 0.03
    tr = nt.nodes.new("ShaderNodeBsdfTransparent")
    mx = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(al.outputs[0], mx.inputs["Fac"])
    nt.links.new(tr.outputs[0], mx.inputs[1])
    nt.links.new(em.outputs[0], mx.inputs[2])
    nt.links.new(mx.outputs[0], out.inputs["Surface"])
    return m


def module_mat(kind, strength=2.2, alpha=0.82):
    col = lin(GAMECOL[kind])
    m = bpy.data.materials.new("Mod_" + kind)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    lw = nt.nodes.new("ShaderNodeLayerWeight")
    lw.inputs["Blend"].default_value = 0.4
    st = nt.nodes.new("ShaderNodeMath")
    st.operation = "MULTIPLY_ADD"
    nt.links.new(lw.outputs["Facing"], st.inputs[0])
    st.inputs[1].default_value = strength * 1.4
    st.inputs[2].default_value = strength * 0.55
    em = nt.nodes.new("ShaderNodeEmission")
    em.inputs["Color"].default_value = (*col, 1)
    nt.links.new(st.outputs[0], em.inputs["Strength"])
    tr = nt.nodes.new("ShaderNodeBsdfTransparent")
    mx = nt.nodes.new("ShaderNodeMixShader")
    mx.inputs["Fac"].default_value = alpha
    nt.links.new(tr.outputs[0], mx.inputs[1])
    nt.links.new(em.outputs[0], mx.inputs[2])
    nt.links.new(mx.outputs[0], out.inputs["Surface"])
    return m


def module_box(root, kind, center_studs, size_studs, bevel=0.25):
    bpy.ops.mesh.primitive_cube_add(size=1)
    ob = bpy.context.active_object
    ob.name = "Mod_" + kind
    ob.scale = size_studs
    ob.location = center_studs
    bv = ob.modifiers.new("bv", "BEVEL")
    bv.width = bevel
    bv.segments = 3
    bv.limit_method = "NONE"
    ob.parent = root
    ob.data.materials.append(module_mat(kind))
    return ob


T90_MODULES = [   # T-90M（布局 e3，WtDamage.lua）：模型坐标（格），X 右、Y 前、Z 上
    ("crew", (0.0, 7.1, 2.7), (1.5, 1.7, 1.9), "驾驶员"),
    ("crew", (-1.75, 0.6, 4.4), (1.3, 1.5, 1.9), "炮长"),
    ("crew", (1.85, 0.1, 4.6), (1.3, 1.5, 1.9), "车长"),
    ("ammo", (2.65, 6.35, 2.55), (1.7, 1.9, 2.2), "前右油箱架备弹"),
    ("fuel", (2.65, 4.2, 2.55), (1.7, 2.0, 2.2), "油箱"),
    ("fuel", (-2.8, 4.6, 2.55), (1.5, 2.6, 2.2), "油箱"),
    ("engine", (0.0, -6.6, 2.45), (6.6, 4.6, 2.7), "发动机"),
    ("trans", (0.0, -9.6, 2.1), (6.4, 1.3, 2.2), "传动"),
    ("optics", (-1.95, 2.2, 6.9), (1.3, 1.1, 1.0), "炮长瞄准镜"),
]


def xray_vehicle(key, terr, x, y, yaw, modules=None):
    root, objs = import_model("veh", key, hide_int=False)
    place(root, terr, x, y, yaw)
    gm = ghost_mat()
    dim = ghost_mat((0.25, 0.42, 0.55), edge=1.4, face=0.02)
    for o in objs:
        if o.type != "MESH":
            continue
        nm = o.name
        if "__Int" in nm:
            k = nm.split("__Int_")[-1]
            if k in ("8", "9", "10"):
                mm = module_mat("ammo", 2.0, 0.9)      # 转盘式自动装弹机（模型里本来就有的一圈弹）
            elif k in ("5", "6"):
                mm = module_mat("crew", 1.6, 0.8)      # 炮长、车长的座椅
            else:
                mm = dim
        else:
            mm = gm
        o.data.materials.clear()
        o.data.materials.append(mm)
        o.visible_shadow = False
    out = []
    for (kind, c, sz, label) in (modules or []):
        ob = module_box(root, kind, c, sz)
        if label in ("炮长", "车长", "炮长瞄准镜"):
            ob["turret"] = True
        out.append((kind, label, c))
    return root, out


def xray_world():
    sc = bpy.context.scene
    w = bpy.data.worlds.new("Black")
    sc.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Color"].default_value = (0, 0, 0, 1)
    sc.render.film_transparent = True
    sc.cycles.samples = 48 if QUAL == "final" else 12
    sc.cycles.max_bounces = 2
    sc.cycles.transparent_max_bounces = 64
    sc.view_settings.look = "AgX - Base Contrast" if True else "None"


def freestyle(color=(0.55, 0.92, 1.0), thick=1.0):
    sc = bpy.context.scene
    sc.render.use_freestyle = True
    sc.render.line_thickness_mode = "ABSOLUTE"
    sc.render.line_thickness = thick
    fs = bpy.context.view_layer.freestyle_settings
    fs.crease_angle = math.radians(92)
    ls = fs.linesets[0] if fs.linesets else fs.linesets.new("L")
    ls.select_silhouette = True
    ls.select_border = True
    ls.select_crease = True
    if ls.linestyle is None:
        ls.linestyle = bpy.data.linestyles.new("LS")
    ls.linestyle.color = color
    ls.linestyle.thickness = thick
    ls.linestyle.alpha = 0.75


def save_points(path, pts):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(pts, f, ensure_ascii=False, indent=1)


def shot_xray():
    reset()
    terr = Terrain(size=200, n=8, flat_r=1e9, hill_r=1e9 + 1, hill_amp=0, mtn_r=1e9, mtn_amp=0)
    terr.h = lambda x, y: np.zeros_like(np.asarray(x, dtype=np.float64))
    xray_world()
    root, mods = xray_vehicle("t90m", terr, 0, 0, 0, T90_MODULES)
    cam = camera(Vector((-8.6, 9.9, 5.0)), Vector((1.6, 0.0, 1.45)), lens=33)
    bpy.context.view_layer.update()
    freestyle()
    # 标注要用的点（模型坐标 → 世界 → 画面）
    keys = {
        "tur_front": (0.0, 4.6, 6.6), "hull_front": (0.0, 9.6, 3.3), "carousel": (0.0, -0.3, 2.6), "muzzle": (-0.07, 16.05, 5.27),
        "sight": (-1.95, 2.2, 7.4), "engine": (0.0, -6.6, 3.8), "drv": (0.0, 7.1, 3.6), "gnr": (-1.75, 0.6, 5.4), "cmd": (1.85, 0.1, 5.6),
        "ammoH": (2.65, 6.35, 3.7), "fuel": (2.65, 4.2, 3.7),
    }
    pts = {k: project([world_point(root, v)])[0] for k, v in keys.items()}
    save_points(os.path.splitext(OUT)[0] + ".json", pts)
    render(OUT)


def icon_setup(terr, dist=8.6, ang=40, lens=30, shift_y=0.11):
    # 图标的机位、车的位置朝向（写实、X 光两遍一样算：地形高度同一个函数）
    #   车放在镜头正前方 dist 米、略偏右；镜头对着车左边一点（炮口火往左喷），镜头平移 shift_y 把车压到画面中下部（上半边留给天、烟柱、战机）
    cz = float(terr.h(0, 0))
    c0 = Vector((0, 0, cz + 0.75))
    p = Vector((0.9, dist, 0))
    p.z = float(terr.h(p.x, p.y))
    tc = Vector((c0.x - p.x, c0.y - p.y, 0)).normalized()
    lf = Vector((-1, 0, 0))
    lf = (lf - tc * lf.dot(tc)).normalized()
    d = tc * math.cos(math.radians(ang)) + lf * math.sin(math.radians(ang))
    cam = camera(c0, p + Vector((-2.1, 0, 1.45)), lens=lens, shift=(0, shift_y))
    return cam, p, yaw_towards(d.x, d.y)


def icon_terrain():
    return Terrain(size=5200, n=440, flat_r=70, hill_r=460, hill_amp=55, mtn_r=1100, mtn_amp=330, craters=())


def shot_icon_real():
    sc = reset()
    terr = icon_terrain()
    terr.build(snow_material(0.3))
    sky(elev_deg=6.0, azim_deg=-30, strength=0.22, dust=3.0, air=1.3, sun_str=3.2, sun_temp=3600)
    mist(40, 1300)
    cam, p, yaw = icon_setup(terr)
    t90, t90o = import_model("veh", "t90m")
    place(t90, terr, p.x, p.y, yaw)
    dirty_up(t90o, 0.45)
    tank_fire(t90, (-0.07, 16.05, 5.27), (-0.07, 30.0, 5.27), scale=1.0, light=1100)
    fwd = cam.matrix_world.to_3x3() @ Vector((0, 0, -1))
    rgt = cam.matrix_world.to_3x3() @ Vector((1, 0, 0))
    pw = Vector((fwd.x, fwd.y, 0)).normalized() * 85 + Vector((rgt.x, rgt.y, 0)).normalized() * 24
    burning_wreck(terr, "m1a2dc", pw.x, pw.y, 200, smoke_h=80)
    jp = screen_point(cam, 0.74, 0.12, 110.0)
    left = cam.matrix_world.to_3x3() @ Vector((-1, 0, 0))
    jet("j20", jp, yaw_towards(left.x, left.y) + 10, bank_deg=-20)
    fill_light(cam, 0.6)
    snowfall(cam, n=500)
    camera_dof(cam, (p - cam.matrix_world.translation).length, 5.6)
    sc.view_settings.exposure = -0.35
    compositor(fog=(0.44, 0.43, 0.46), fog_amt=0.4, bloom=0.32, bloom_size=8)
    render(OUT)


def shot_icon_xray():
    sc = reset()
    terr = icon_terrain()
    xray_world()
    cam, p, yaw = icon_setup(terr)
    root, mods = xray_vehicle("t90m", terr, p.x, p.y, yaw, T90_MODULES)
    freestyle(thick=1.4)
    render(OUT)


def turret_yaw(root, objs, deg, extra_names=()):
    # 炮塔（连炮、遥控武器站）绕座圈竖轴转 deg 度（从上往下看逆时针为正）；extra_names：名字里带这些的零件一起转（座椅之类）
    bpy.context.view_layer.update()
    keys = ("__Turret", "__Gun", "__Rws") + tuple(extra_names)
    tur = [o for o in objs if o.type in ("MESH", "EMPTY") and any(k in o.name for k in keys)]
    inv = root.matrix_world.inverted()
    pts = [inv @ (o.matrix_world @ Vector(c)) for o in tur if "__Turret" in o.name and o.type == "MESH" for c in o.bound_box]
    cx = (min(p.x for p in pts) + max(p.x for p in pts)) / 2
    cy = (min(p.y for p in pts) + max(p.y for p in pts)) / 2
    piv = link(bpy.data.objects.new("TurretPivot", None))
    piv.parent = root
    piv.location = (cx, cy, 0)
    bpy.context.view_layer.update()
    for o in tur:
        mw = o.matrix_world.copy()
        o.parent = piv
        o.matrix_world = mw
    piv.rotation_euler = (0, 0, math.radians(deg))
    bpy.context.view_layer.update()
    return piv, (cx, cy)


def rot_local(q, c, deg):
    a = math.radians(deg)
    x, y = q[0] - c[0], q[1] - c[1]
    return (c[0] + x * math.cos(a) - y * math.sin(a), c[1] + x * math.sin(a) + y * math.cos(a), q[2])


COVER_TURRET = -27   # 炮塔往右转（炮伸进画面深处，炮口火不贴着画面左边）


# ---------------------------------------------------------------- 封面：一辆 T-90M 在黄昏雪原上开炮，右半边被「扫描」成 X 光（两遍同机位，compose 拼）
COVER_KEYS = {   # 标注、扫描线要用的点（模型坐标，格）
    "muzzle": (-0.07, 16.05, 5.27), "tur_front": (0.0, 4.6, 6.6), "tur_c": (0.0, 0.3, 6.2), "ring": (0.0, 0.3, 4.4),
    "carousel": (0.0, -0.3, 2.6), "engine": (0.0, -6.6, 3.8), "drv": (0.0, 7.1, 3.6), "gnr": (-1.75, 0.6, 5.4), "cmd": (1.85, 0.1, 5.6),
    "sight": (-1.95, 2.2, 7.4), "hull_front": (0.0, 9.6, 3.3), "rear": (0.0, -11.0, 4.0), "ammoH": (2.65, 6.35, 3.7),
    "tur_rear": (0.0, -4.4, 6.4), "hull_top_rear": (0.0, -8.5, 4.6),
}


def cover_setup(terr):
    # 低机位（1 米）、35 mm、车在 13 米外略偏右；车头离「正对镜头」往画面左转 52°（3/4 前侧，炮伸向画面左边）
    cz = float(terr.h(0, 0))
    c0 = Vector((0, 0, cz + 1.05))
    p = Vector((2.0, 13.6, 0))
    p.z = float(terr.h(p.x, p.y))
    tc = Vector((c0.x - p.x, c0.y - p.y, 0)).normalized()
    lf = Vector((-1, 0, 0))
    lf = (lf - tc * lf.dot(tc)).normalized()
    d = tc * math.cos(math.radians(52)) + lf * math.sin(math.radians(52))
    cam = camera(c0, p + Vector((-1.5, 0, 1.7)), lens=35, shift=(0, 0.04))
    return cam, p, yaw_towards(d.x, d.y)


TURRET_KEYS = ("muzzle", "tur_front", "tur_c", "gnr", "cmd", "sight", "tur_rear")


def cover_points(root, c):
    bpy.context.view_layer.update()
    pts = {k: project([world_point(root, rot_local(v, c, COVER_TURRET) if k in TURRET_KEYS else v)])[0] for k, v in COVER_KEYS.items()}
    save_points(os.path.splitext(OUT)[0] + ".json", pts)


def shot_cover_real():
    sc = reset()
    terr = icon_terrain()
    terr.build(snow_material(0.3))
    sky(elev_deg=3.2, azim_deg=-30, strength=0.3, dust=2.6, air=1.1, sun_str=3.8, sun_temp=3300)
    mist(45, 1400)
    cam, p, yaw = cover_setup(terr)
    t90, t90o = import_model("veh", "t90m")
    place(t90, terr, p.x, p.y, yaw)
    dirty_up(t90o, 0.45)
    piv, c = turret_yaw(t90, t90o, COVER_TURRET)
    tank_fire(t90, rot_local((-0.07, 16.05, 5.27), c, COVER_TURRET), rot_local((-0.07, 30.0, 5.27), c, COVER_TURRET), scale=1.0, light=700)
    left = cam.matrix_world.to_3x3() @ Vector((-1, 0, 0))
    # 远处、炮管后面：炮塔掀掉的 M1A2 烧着，黑烟柱往右上飘（逆光剪影）
    pw = screen_ground_at(cam, terr, 0.215, 190.0)
    burning_wreck(terr, "m1a2dc", pw.x, pw.y, 140, smoke_h=110)
    # 右边远处：一团爆炸 + 烟
    pe = screen_ground_at(cam, terr, 0.86, 320.0)
    fireball("FarBoom", pe + Vector((0, 0, 4)), 4.0, None, temp=1800, strength=4, rough=0.8)
    volume_blob("FarSmoke", pe + Vector((6, 0, 22)), 12, color=(0.05, 0.05, 0.05), density=1.1, noise_scale=1.0, stretch=(0.8, 0.8, 1.9),
                rot=(0, 0.3, 0))
    # 天上：两架歼-20（起落架收着）从右往左、开加力
    for (u, vv, dep) in ((0.52, 0.13, 150.0), (0.63, 0.075, 175.0)):
        jp = screen_point(cam, u, vv, dep)
        jet("j20", jp, yaw_towards(left.x, left.y) + 12, bank_deg=-20)
    cover_points(t90, c)
    camera_dof(cam, (p - cam.matrix_world.translation).length, 6.3)
    sc.view_settings.exposure = -0.3
    fill_light(cam, 0.6)
    snowfall(cam, n=700)
    compositor(fog=(0.5, 0.45, 0.43), fog_amt=0.28, bloom=0.22, bloom_size=7)
    render(OUT)


def shot_cover_xray():
    sc = reset()
    terr = icon_terrain()
    xray_world()
    cam, p, yaw = cover_setup(terr)
    root, mods = xray_vehicle("t90m", terr, p.x, p.y, yaw, T90_MODULES)
    objs = [o for o in bpy.data.objects if o.parent is not None]
    for o in objs:   # 炮塔里的模块（炮长、车长、炮长镜）跟炮塔一起转
        if o.name.startswith("Mod_") and o.get("turret"):
            o.name = o.name + "__Rws_mod"
    piv, c = turret_yaw(root, objs, COVER_TURRET, extra_names=("__Int_5", "__Int_6"))
    cover_points(root, c)
    freestyle(thick=1.25)
    render(OUT)


# ---------------------------------------------------------------- 全家福：models/veh 里全部 42 个真模型（ERA 砖块、旧版 M1A1 不算）
LINEUP_NAMES = {
    "t90m": "T-90M", "ztz99a2": "99A 主战坦克", "m1a2dc": "M1A2 SEPv2", "leo2a7v": "豹 2A7V", "type10": "10 式主战坦克", "leclerc": "勒克莱尔",
    "bmpt": "BMPT「终结者」", "t72b3": "T-72B3", "t80u": "T-80U", "ztz96": "96 式主战坦克", "m1a1i": "M1A1 艾布拉姆斯", "leo2a6": "豹 2A6",
    "t64": "T-64", "type74": "74 式主战坦克", "m60a3": "M60A3 巴顿", "leo1": "豹 1", "type59": "59 式中型坦克", "t3485": "T-34-85",
    "su100": "SU-100", "mbt70": "KPz 70", "m551": "M551 谢里登", "zbd04g": "04 式步战车（改）", "zbl08g": "08 式步战车（改）",
    "m2a3": "M2A3 布雷德利", "bmp2": "BMP-2", "bmp1": "BMP-1", "marder": "黄鼠狼 1A3", "stryker": "M-SHORAD", "pantsir": "铠甲-S1",
    "gepard": "猎豹 防空坦克", "t625": "PGL-625", "m163": "M163 火神", "strela1": "9K31「箭-1」", "cram": "C-RAM", "patriot": "爱国者",
    "m109": "M109 自行榴弹炮", "pzh2000": "PzH 2000", "m270": "M270 火箭炮", "brdm2": "BRDM-2", "type87rcv": "87 式侦察车",
    "jltv": "JLTV", "hmmwv": "悍马",
}
LINEUP = [
    ["t90m", "ztz99a2", "m1a2dc", "leo2a7v", "type10", "leclerc", "bmpt"],
    ["t72b3", "t80u", "ztz96", "m1a1i", "leo2a6", "t64", "type74"],
    ["m60a3", "leo1", "type59", "t3485", "su100", "mbt70", "m551"],
    ["zbd04g", "zbl08g", "m2a3", "bmp2", "bmp1", "marder", "stryker"],
    ["pantsir", "gepard", "t625", "m163", "strela1", "cram", "patriot"],
    ["m109", "pzh2000", "m270", "brdm2", "type87rcv", "jltv", "hmmwv"],
]


def studio_floor():
    m = bpy.data.materials.new("Floor")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (0.018, 0.02, 0.024, 1)
    # 地上一层很淡的青色网格（每 2 米一格、每 10 米一粗线）：工程图纸的感觉
    tcg = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(tcg.outputs["Object"], sep.inputs[0])
    def gridline(step, width, axis):
        md = nt.nodes.new("ShaderNodeMath")
        md.operation = "PINGPONG"
        nt.links.new(sep.outputs[axis], md.inputs[0])
        md.inputs[1].default_value = step / 2
        lt = nt.nodes.new("ShaderNodeMath")
        lt.operation = "LESS_THAN"
        nt.links.new(md.outputs[0], lt.inputs[0])
        lt.inputs[1].default_value = width
        return lt
    acc = None
    for (step, width, k) in ((2.0, 0.018, 0.35), (10.0, 0.035, 1.0)):
        for axis in ("X", "Y"):
            lt = gridline(step, width, axis)
            mul = nt.nodes.new("ShaderNodeMath")
            mul.operation = "MULTIPLY"
            nt.links.new(lt.outputs[0], mul.inputs[0])
            mul.inputs[1].default_value = k
            if acc is None:
                acc = mul
            else:
                mx = nt.nodes.new("ShaderNodeMath")
                mx.operation = "MAXIMUM"
                nt.links.new(acc.outputs[0], mx.inputs[0])
                nt.links.new(mul.outputs[0], mx.inputs[1])
                acc = mx
    em = nt.nodes.new("ShaderNodeMath")
    em.operation = "MULTIPLY"
    nt.links.new(acc.outputs[0], em.inputs[0])
    em.inputs[1].default_value = 0.35
    nt.links.new(em.outputs[0], b.inputs["Emission Strength"])
    b.inputs["Emission Color"].default_value = (0.12, 0.45, 0.75, 1)
    b.inputs["Roughness"].default_value = 0.32
    b.inputs["Specular IOR Level"].default_value = 0.6
    tc = nt.nodes.new("ShaderNodeTexCoord")
    nz = nt.nodes.new("ShaderNodeTexNoise")
    nz.inputs["Scale"].default_value = 0.08
    nz.inputs["Detail"].default_value = 6
    nt.links.new(tc.outputs["Object"], nz.inputs["Vector"])
    rr = nt.nodes.new("ShaderNodeMapRange")
    nt.links.new(nz.outputs["Fac"], rr.inputs["Value"])
    rr.inputs["To Min"].default_value = 0.22
    rr.inputs["To Max"].default_value = 0.5
    nt.links.new(rr.outputs["Result"], b.inputs["Roughness"])
    bpy.ops.mesh.primitive_plane_add(size=1600, location=(0, 0, 0))
    fl = bpy.context.active_object
    fl.data.materials.append(m)
    return fl


def shot_lineup():
    sc = reset()
    flat = Terrain(size=10, n=4)
    flat.h = lambda x, y: np.zeros_like(np.asarray(x, dtype=np.float64))
    studio_floor()
    w = bpy.data.worlds.new("Studio")
    sc.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.012, 0.016, 0.022, 1)
    w.node_tree.nodes["Background"].inputs["Strength"].default_value = 1.0
    # 主光：镜头这边上方偏左（软）；轮廓光：后面两盏（冷、暖各一，把车的边勾出来）；顶上一盏很弱的补光
    for (el, az, st, col, ang) in ((46, 200, 2.6, (1.0, 0.95, 0.88), 18), (18, -20, 3.0, (0.55, 0.72, 1.0), 4),
                                   (20, 40, 2.2, (1.0, 0.78, 0.55), 4), (80, 90, 0.5, (0.8, 0.85, 1.0), 40)):
        ld = bpy.data.lights.new("L", "SUN")
        ld.energy, ld.color, ld.angle = st, col, math.radians(ang)
        ob = link(bpy.data.objects.new("L", ld))
        e, a = math.radians(el), math.radians(az)
        dv = Vector((math.sin(a) * math.cos(e), math.cos(a) * math.cos(e), math.sin(e)))
        ob.rotation_euler = (-dv).to_track_quat("-Z", "Y").to_euler()
    gx, gy = 11.8, 13.5
    rows = len(LINEUP)
    center = Vector((0, (rows - 1) * gy / 2 - 6, 0))
    cam = camera(center + Vector((0, -86, 70)), center + Vector((0, -3, 0)), lens=41, shift=(0, 0.0))
    tags = []
    for r, row in enumerate(LINEUP):
        for c, key in enumerate(row):
            x = (c - (len(row) - 1) / 2) * gx + (r % 2) * 3.0
            y = r * gy
            root, objs = import_model("veh", key)
            tc = Vector((cam.matrix_world.translation.x - x, cam.matrix_world.translation.y - y, 0)).normalized()
            lf = Vector((-tc.y, tc.x, 0))   # 视线左手边
            dv = tc * math.cos(math.radians(38)) + lf * math.sin(math.radians(38))
            place(root, flat, x, y, yaw_towards(dv.x, dv.y))
            bpy.context.view_layer.update()
            pts = [o.matrix_world @ Vector(cc) for o in objs if o.type == "MESH" and not o.hide_render for cc in o.bound_box]
            pp = project(pts)
            xs = [q[0] for q in pp]
            ys = [q[1] for q in pp]
            tags.append({"key": key, "name": LINEUP_NAMES.get(key, key), "x": (min(xs) + max(xs)) / 2, "y": max(ys), "top": min(ys)})
    save_points(os.path.splitext(OUT)[0] + ".json", tags)
    sc.view_settings.exposure = -0.2
    compositor(fog=(0.02, 0.025, 0.03), fog_amt=0.0, bloom=0.15, bloom_size=7)
    render(OUT)


SHOTS = {"hero": shot_hero, "xray": shot_xray, "icon_real": shot_icon_real, "icon_xray": shot_icon_xray, "lineup": shot_lineup,
         "cover_real": shot_cover_real, "cover_xray": shot_cover_xray, "desert": shot_desert}

if __name__ == "__main__":
    SHOTS[SHOT]()
