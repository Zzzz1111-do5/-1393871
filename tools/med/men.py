# 「铁冠」士兵模型：Quaternius 通用人体 + 服装 + 自建盔甲 / 头盔 + 兵器，按兵种拼成一个蒙皮网格，烘一张 1024 图，导出给 Roblox 导入。
#   blender -b --disable-autoexec --python tools/med/men.py -- <素材根目录> <输出目录> [--only 名,名] [--preview 目录] [--nobake]
# 每个兵种一个 .glb（models/med/men/<名>.glb）：一副骨架（23 根 + 弓弦、箭两根自加骨）+ 一块网格 K_<名>（≤ 4 根骨头 / 顶点）。
#   贴图 alpha < 1 的地方是「国色」：RGB 黑、alpha = 压暗的程度——Roblox 里 SurfaceAppearance（AlphaMode = Overlay）/ TextureID 的透明处露出 MeshPart.Color，
#   游戏里把 Color 设成势力的颜色，一套模型给哪国都行。
import bpy, bmesh, sys, os, math, json, random
from mathutils import Vector, Matrix, Quaternion
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import medlib as L
import rigkit as K

A = L.ARGV
X, OUT = A[0], A[1]
ONLY = None
PREVIEW = None
NOBAKE = False
TEX = 1024
i = 2
while i < len(A):
    if A[i] == "--only":
        ONLY = set(A[i + 1].split(","))
        i += 1
    elif A[i] == "--preview":
        PREVIEW = A[i + 1]
        i += 1
    elif A[i] == "--nobake":
        NOBAKE = True
    elif A[i] == "--tex":
        TEX = int(A[i + 1])
        i += 1
    i += 1
P = L.paths(X)
random.seed(7)

# ---------------------------------------------------------------- 兵种
# outfit 部件：Body 上衣、Legs 裤子、Feet 鞋、Arms 护臂；ranger 还有 Head_Hood 兜帽、Acc_Pauldron 肩甲、Arms_Bracer、Body_Belts、Feet_Boots、Feet_KneePads
VARIANTS = {
    "levy_a": dict(skin="Dark", outfit="Male_Peasant", parts=["Legs", "Arms"], hair=["Hair_Beard", "Eyebrows_Regular"],
                   hairtint=(0.42, 0.30, 0.22), helm="kettle", gambeson=(0.50, 0.40, 0.27), hose=(0.30, 0.24, 0.18), kit=["spear", "round"]),
    "levy_b": dict(skin="Ligh", outfit="Male_Peasant", parts=["Legs", "Arms"], hair=["Hair_SimpleParted", "Eyebrows_Regular"],
                   hairtint=(0.55, 0.40, 0.24), helm="cap", gambeson=(0.66, 0.61, 0.50), hose=(0.36, 0.34, 0.30), kit=["spear", "round"]),
    "maa_a": dict(skin="Ligh", outfit="Male_Peasant", parts=["Legs"], hair=["Hair_Beard", "Eyebrows_Regular"], hairtint=(0.28, 0.20, 0.15),
                  hose=(0.24, 0.22, 0.20), armor=["mail", "surcoat"], helm="nasal", kit=["sword", "heater", "scabbard"]),
    "maa_b": dict(skin="Dark", outfit="Male_Peasant", parts=["Legs"], hair=["Eyebrows_Regular"], hairtint=(0.2, 0.16, 0.13),
                  hose=(0.32, 0.26, 0.2), armor=["mail", "surcoat"], helm="kettle", kit=["sword", "heater", "scabbard"]),
    "archer_a": dict(skin="Ligh", outfit="Male_Ranger", parts=["Body", "Legs", "Feet_Boots", "Feet_KneePads", "Arms", "Arms_Bracer", "Body_Belts", "Head_Hood"],
                     hair=["Hair_Beard", "Eyebrows_Regular"], hairtint=(0.5, 0.33, 0.2), hood="team", tunic=(0.52, 0.47, 0.36),
                     kit=["bow", "quiver", "dagger"]),
    "archer_b": dict(skin="Dark", outfit="Male_Ranger", parts=["Body", "Legs", "Feet_Boots", "Feet_KneePads", "Arms", "Arms_Bracer", "Body_Belts", "Acc_Pauldron"],
                     hair=["Hair_Buzzed", "Eyebrows_Regular"], hairtint=(0.22, 0.17, 0.14), helm="cap", tunic=(0.44, 0.46, 0.33),
                     kit=["bow", "quiver", "dagger"]),
    "knight": dict(skin="Ligh", outfit="Male_Peasant", parts=[], hair=[], armor=["mail", "chausses", "surcoat"], helm="great",
                   kit=["lance", "heater", "scabbard"]),
    "lord": dict(skin="Ligh", outfit="Male_Peasant", parts=[], hair=[], armor=["mail", "chausses", "surcoat", "cape"], helm="great_crown",
                 kit=["sword", "heater", "scabbard"]),
    # ---- 第八十九包加的兵种（一种一个模型）
    # 长枪方阵：国色绗缝棉甲、宽檐盔、5 米长枪
    "pike": dict(skin="Ligh", outfit="Male_Peasant", parts=["Legs", "Arms"], hair=["Hair_Beard", "Eyebrows_Regular"], hairtint=(0.36, 0.26, 0.18),
                 gambeson_team=True, hose=(0.28, 0.27, 0.25), helm="kettle", kit=["pike", "scabbard"]),
    # 戟兵：锁甲 + 国色布面甲（铜钉）+ 尖顶盔，戟
    "halberd": dict(skin="Dark", outfit="Male_Peasant", parts=["Legs"], hair=["Eyebrows_Regular"], hairtint=(0.2, 0.16, 0.13),
                    hose=(0.30, 0.26, 0.22), armor=["mail", "brigandine"], helm="bascinet", kit=["halberd", "scabbard"]),
    # 斧兵：锁甲 + 锁甲头巾 + 护鼻盔，长柄斧，背上一面圆盾（国色）
    "axe": dict(skin="Ligh", outfit="Male_Peasant", parts=["Legs"], hair=["Hair_Beard", "Eyebrows_Regular"], hairtint=(0.55, 0.38, 0.2),
                hose=(0.33, 0.28, 0.22), armor=["mail"], helm="coif_nasal", kit=["daneaxe", "backshield"]),
    # 大剑士：锁甲 + 板甲护臂、肩甲 + 罩袍 + 尖顶盔，双手大剑
    "gsword": dict(skin="Ligh", outfit="Male_Peasant", parts=["Legs"], hair=["Hair_SimpleParted", "Eyebrows_Regular"], hairtint=(0.3, 0.22, 0.16),
                   hose=(0.25, 0.23, 0.21), armor=["mail", "plates_arms", "surcoat"], helm="bascinet", kit=["gsword"]),
    # 徒步骑士：全身锁甲 + 板甲（护臂、护腿、护膝、肩甲）+ 罩袍 + 平顶大盔，战锤 + 鸢盾
    "footknight": dict(skin="Ligh", outfit="Male_Peasant", parts=[], hair=[], armor=["mail", "chausses", "plates", "surcoat"], helm="great",
                       kit=["hammer", "heater", "scabbard"]),
    # 标枪兵：游侠的裤子靴子 + 国色短衫 + 布帽，三支标枪 + 小圆盾
    "jav": dict(skin="Dark", outfit="Male_Ranger", parts=["Legs", "Feet_Boots", "Arms", "Body_Belts"], hair=["Hair_Buzzed", "Eyebrows_Regular"],
                hairtint=(0.2, 0.15, 0.12), tunic_team=True, helm="cap", kit=["javelins", "buckler"]),
    # 猎弓手：游侠的兜帽（本色）+ 国色短衫，弓 + 箭袋
    "hunter": dict(skin="Ligh", outfit="Male_Ranger", parts=["Legs", "Feet_Boots", "Arms", "Head_Hood"], hair=["Hair_Beard", "Eyebrows_Regular"],
                   hairtint=(0.42, 0.3, 0.2), tunic_team=True, kit=["bow", "quiver", "dagger"]),
    # 弩手：棉甲 + 国色罩衫 + 宽檐盔，弩 + 腰上的弩矢筒 + 短剑
    "xbow": dict(skin="Dark", outfit="Male_Peasant", parts=["Legs", "Arms"], hair=["Eyebrows_Regular"], hairtint=(0.2, 0.16, 0.13),
                 gambeson=(0.55, 0.50, 0.40), hose=(0.30, 0.27, 0.23), armor=["tabard"], helm="kettle", kit=["xbow", "boltcase", "scabbard"]),
    # 大盾弩手：锁甲 + 宽檐盔，弩 + 弩矢筒 + 背上的大盾（国色、中间一道白）
    "pavise": dict(skin="Ligh", outfit="Male_Peasant", parts=["Legs", "Arms"], hair=["Hair_Beard", "Eyebrows_Regular"], hairtint=(0.3, 0.22, 0.15),
                   hose=(0.28, 0.25, 0.22), armor=["mail"], helm="kettle", kit=["xbow", "boltcase", "pavise"]),
    # 侍从骑兵：国色棉甲 + 护鼻盔，骑矛 + 圆盾
    "sergeant": dict(skin="Ligh", outfit="Male_Peasant", parts=["Legs", "Arms"], hair=["Eyebrows_Regular"], hairtint=(0.3, 0.2, 0.14),
                     gambeson_team=True, hose=(0.30, 0.26, 0.22), helm="nasal", kit=["spear", "round"]),
    # 骑射手：锁甲短衫 + 国色兜帽 + 游侠护臂、靴子，弓 + 箭袋
    "hbow": dict(skin="Dark", outfit="Male_Ranger", parts=["Legs", "Feet_Boots", "Arms_Bracer", "Head_Hood"], hair=["Hair_Beard", "Eyebrows_Regular"],
                 hairtint=(0.18, 0.14, 0.11), hood="team", armor=["mail"], kit=["bow", "quiver"]),
    # 铁甲骑士：全身锁甲 + 板甲 + 罩袍 + 带国色盔饰的平顶大盔，骑枪 + 鸢盾
    "hknight": dict(skin="Ligh", outfit="Male_Peasant", parts=[], hair=[], armor=["mail", "chausses", "plates", "surcoat"], helm="great_crest",
                    kit=["lance", "heater", "scabbard"]),
}
if ONLY:
    VARIANTS = {k: v for k, v in VARIANTS.items() if k in ONLY}

# ---------------------------------------------------------------- 材质（先清场：清场会把之前建的材质都删掉）
L.reset()
M_STEEL = L.mat_metal("steel", (0.62, 0.63, 0.64), 0.38, 0.4)
M_STEEL_D = L.mat_metal("steel_dark", (0.40, 0.40, 0.41), 0.5, 0.5)
M_MAIL = L.mat_mail("mail")
M_BRASS = L.mat_metal("brass", (0.72, 0.55, 0.26), 0.35, 0.25)
M_GOLD = L.mat_metal("gold", (0.86, 0.66, 0.26), 0.28, 0.15)
M_LEATHER = L.mat_leather("leather", (0.25, 0.15, 0.08))
M_LEATHER_D = L.mat_leather("leather_dark", (0.12, 0.08, 0.05))
M_LINEN = L.mat_cloth("linen", (0.62, 0.56, 0.45), fold=0.3)
M_WOOD = L.mat_wood("wood", (0.42, 0.27, 0.15))
M_FLETCH = L.mat_plain("fletch", (0.82, 0.80, 0.74), 0.0, 0.8)
M_STRING = L.mat_plain("string", (0.78, 0.74, 0.62), 0.0, 0.7)
M_BLACK = L.mat_plain("slit", (0.01, 0.01, 0.01), 0.0, 0.9)


def team_cloth(name, lo=0.12, hi=0.42):
    """国色布：底色黑；烘图时 alpha = 褶子压暗（lo～hi）。"""
    m = L.mat_cloth(name, (0.6, 0.1, 0.1), team=lo, fold=0.4)
    nt, p = L._bsdf(m)
    for l in list(p.inputs["Base Color"].links):
        nt.links.remove(l)
    p.inputs["Base Color"].default_value = (0, 0, 0, 1)
    m["alpha_lo"], m["alpha_hi"] = lo, hi
    return m


def team_wood(name):
    m = L.mat_wood(name, (0.5, 0.3, 0.2))
    nt, p = L._bsdf(m)
    for l in list(p.inputs["Base Color"].links):
        nt.links.remove(l)
    p.inputs["Base Color"].default_value = (0, 0, 0, 1)
    p.inputs["Roughness"].default_value = 0.75
    m["team"] = 0.2
    m["alpha_lo"], m["alpha_hi"] = 0.10, 0.42
    return m


M_TEAM = team_cloth("team_cloth")
M_TEAM_WOOD = team_wood("team_wood")
M_TRIM = L.mat_cloth("trim", (0.55, 0.42, 0.16), fold=0.2)
M_TUNIC_TEAM = team_cloth("team_tunic", lo=0.16, hi=0.46)


def team_quilt(name):
    """国色绗缝棉甲：国色布 + 竖条缝线（缝线处压得更暗；凹凸进法线图）。"""
    m = team_cloth(name, lo=0.16, hi=0.48)
    nt, p = L._bsdf(m)
    tc = nt.nodes.new("ShaderNodeTexCoord")
    wave = nt.nodes.new("ShaderNodeTexWave")
    wave.wave_type = "BANDS"
    wave.bands_direction = "X"
    wave.inputs["Scale"].default_value = 16.0
    wave.inputs["Distortion"].default_value = 0.8
    nt.links.new(tc.outputs["Object"], wave.inputs["Vector"])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.5
    nt.links.new(wave.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], p.inputs["Normal"])
    return m


def team_brig(name):
    """布面甲：国色布 + 一排排铜钉（规则 Voronoi 点；铜钉处不是国色：烘图时遮罩节点 rivet 输出 1）。"""
    m = team_cloth(name, lo=0.14, hi=0.44)
    nt, p = L._bsdf(m)
    tc = nt.nodes.new("ShaderNodeTexCoord")
    vor = nt.nodes.new("ShaderNodeTexVoronoi")
    vor.inputs["Scale"].default_value = 34.0
    vor.inputs["Randomness"].default_value = 0.0
    nt.links.new(tc.outputs["Object"], vor.inputs["Vector"])
    dot = nt.nodes.new("ShaderNodeMath")
    dot.name = "rivet"
    dot.operation = "LESS_THAN"
    nt.links.new(vor.outputs["Distance"], dot.inputs[0])
    dot.inputs[1].default_value = 0.17
    brass = L.lin((0.74, 0.56, 0.26))
    mixc = nt.nodes.new("ShaderNodeMix")
    mixc.data_type = "RGBA"
    nt.links.new(dot.outputs[0], mixc.inputs["Factor"])
    mixc.inputs[6].default_value = (0, 0, 0, 1)
    mixc.inputs[7].default_value = (brass[0], brass[1], brass[2], 1)
    nt.links.new(mixc.outputs[2], p.inputs["Base Color"])
    nt.links.new(dot.outputs[0], p.inputs["Metallic"])
    rr = nt.nodes.new("ShaderNodeMapRange")
    rr.inputs["To Min"].default_value = 0.85
    rr.inputs["To Max"].default_value = 0.35
    nt.links.new(dot.outputs[0], rr.inputs["Value"])
    nt.links.new(rr.outputs["Result"], p.inputs["Roughness"])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.6
    bump.inputs["Distance"].default_value = 0.003
    nt.links.new(vor.outputs["Distance"], bump.inputs["Height"])
    bump.invert = True
    nt.links.new(bump.outputs["Normal"], p.inputs["Normal"])
    m["mask_node"] = "rivet"
    return m


M_QUILT_TEAM = team_quilt("team_quilt")
M_BRIG = team_brig("team_brig")
M_PLATE = L.mat_metal("plate", (0.70, 0.71, 0.72), 0.30, 0.25)

# ---------------------------------------------------------------- 底子：身体 + 骨架
coll_src = bpy.data.collections.new("src")
bpy.context.scene.collection.children.link(coll_src)
objs = L.imp(P["body"])
RIG = [o for o in objs if o.type == "ARMATURE"][0]
RIG.name = "MedRig"
RIG.data.name = "MedRig"
BODY = [o for o in objs if o.name.startswith("SuperHero")][0]
EYES = [o for o in objs if o.name.startswith("Eyes")][0]
BROWS0 = [o for o in objs if o.name.startswith("Eyebrows")]
L.kill([o for o in objs if o.type == "MESH" and not o.vertex_groups] + BROWS0)
for o in (BODY, EYES):
    bpy.context.scene.collection.objects.unlink(o)
    coll_src.objects.link(o)
    o.hide_render = True

# 皮肤两种（Dark 偏黑、Ligh 偏白）：换底色贴图
SKIN = {}
for sk in ("Dark", "Ligh"):
    m = BODY.data.materials[0].copy()
    m.name = "skin_" + sk
    for n in m.node_tree.nodes:
        if n.type == "TEX_IMAGE" and n.image and "BaseColor" not in n.image.name and ("_Dark" in n.image.name or "_Ligh" in n.image.name):
            n.image = bpy.data.images.load(P["skin"] + "/T_Superhero_Male_" + sk + ".png", check_existing=True)
    SKIN[sk] = m

# 头的尺寸（头盔按这个做）
hb = L.group_bounds(BODY, "Head", 0.6)
HMIN, HMAX = hb
eb = [EYES.matrix_world @ v.co for v in EYES.data.vertices]
EYE_Z = sum(p.z for p in eb) / len(eb)
EYE_Y = min(p.y for p in eb)
HCY = (HMIN.y + HMAX.y) * 0.5
HRX = (HMAX.x - HMIN.x) * 0.5
HRY = (HMAX.y - HMIN.y) * 0.5
HTOP = HMAX.z
print("head", HMIN, HMAX, "eye z", EYE_Z, "eye y", EYE_Y)

# 服装、头发源文件（每个只导一次，每个兵种复制）
SRC = {}


def src(kind, name):
    key = kind + "/" + name
    if key in SRC:
        return SRC[key]
    path = (P["outfit"] + "/" + name + ".gltf") if kind == "outfit" else (P["hair"] + "/" + name + ".gltf")
    got = L.imp(path)
    meshes = [o for o in got if o.type == "MESH" and o.vertex_groups]
    L.kill([o for o in got if o not in meshes])
    for o in meshes:
        L.bind(o, RIG)
        bpy.context.scene.collection.objects.unlink(o)
        coll_src.objects.link(o)
        o.hide_render = True
        part = o.name.split(name + "_")[-1].split(".")[0]
        if kind == "outfit" and part in MIRROR_PARTS:
            mirror_half(o)
    SRC[key] = meshes
    return meshes


# 农夫、游侠的裤子和靴子：网格左右对称，贴图故意画成一条裤腿撕破、一只脚光着（设计如此）。
#   当兵的两条腿都要穿好：删掉左半边（+x，人物自己的左腿），把完整的右半边镜像过去（顶点组 _l / _r 跟着对调）
MIRROR_PARTS = {"Legs", "Feet", "Feet_Boots", "Feet_KneePads"}


def mirror_half(o):
    bm = bmesh.new()
    bm.from_mesh(o.data)
    kill_f = [f for f in bm.faces if f.calc_center_median().x > 0.0005]
    bmesh.ops.delete(bm, geom=kill_f, context="FACES")
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.to_mesh(o.data)
    bm.free()
    m = o.modifiers.new("mir", "MIRROR")
    m.use_axis[0] = True
    m.use_mirror_merge = True
    m.merge_threshold = 0.0008
    m.use_mirror_vertex_groups = True
    bpy.context.view_layer.objects.active = o
    with bpy.context.temp_override(object=o, active_object=o):
        bpy.ops.object.modifier_move_to_index(modifier="mir", index=0)
    L.apply_mod(o, "mir")


def tint_mat(m, rgb, name):
    """头发染色：底色贴图乘一个颜色（原图是灰白的）。"""
    m2 = m.copy()
    m2.name = name
    nt = m2.node_tree
    p = nt.nodes.get("Principled BSDF")
    lk = p.inputs["Base Color"].links
    if lk:
        srcs = lk[0].from_socket
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.inputs["Factor"].default_value = 1.0
        nt.links.new(srcs, mix.inputs[6])
        mix.inputs[7].default_value = (rgb[0] * 1.6, rgb[1] * 1.6, rgb[2] * 1.6, 1)
        nt.links.new(mix.outputs[2], p.inputs["Base Color"])
    return m2


# ---------------------------------------------------------------- 程序生成的盔甲
def fit_out(bvh, co, n, base, gap, maxd=0.16):
    """从身体表面沿法线往外：要盖过 bvh 那层（衣服、锁甲）就推到它外面 gap，否则推 base。"""
    if bvh is None:
        return base
    hit = bvh.ray_cast(co + n * 0.001, n, maxd)
    if hit[0] is not None:
        return max(base, hit[3] + gap)
    return base


def vg_names(o):
    return {vg.index: vg.name for vg in o.vertex_groups}


ARM = {"upperarm_l", "lowerarm_l", "hand_l", "upperarm_r", "lowerarm_r", "hand_r"}


def make_mail(name, under, sleeves=0.62, low=0.60, coll=None):
    """锁子甲长袍：脖子到膝盖上、袖子到小臂中段；推到下面衣服外面 1.2 厘米。"""
    bvh = L.bvh_of(under) if under else None

    def keep(f, cos):
        return all(low <= c.z <= 1.56 and abs(c.x) <= sleeves for c in cos)

    return L.shell(BODY, name, keep, lambda co, n: fit_out(bvh, co, n, 0.022, 0.012), M_MAIL, coll, smooth=8)


def make_chausses(name, coll=None):
    """锁甲护腿：从膝盖上到脚面整条腿（骑士）。"""
    def keep(f, cos):
        return all(c.z <= 0.64 and abs(c.x) < 0.3 for c in cos)

    return L.shell(BODY, name, keep, lambda co, n: 0.014, M_MAIL, coll, smooth=4)


def make_hose(name, rgb, coll=None):
    """长筒袜（毛料）：脚到大腿中，贴身 6 毫米。"""
    m = L.mat_cloth(name + "_m", rgb, fold=0.25, weave=420.0)

    def keep(f, cos):
        return all(c.z <= 0.70 and abs(c.x) < 0.3 for c in cos)

    return L.shell(BODY, name, keep, lambda co, n: 0.006, m, coll, smooth=3)


def make_shoes(name, under, coll=None):
    """皮鞋（翻面软鞋）：脚踝以下，盖在袜子 / 锁甲护腿外面。"""
    bvh = L.bvh_of(under) if under else None

    def keep(f, cos):
        return all(c.z <= 0.125 and abs(c.x) < 0.3 for c in cos)

    return L.shell(BODY, name, keep, lambda co, n: fit_out(bvh, co, n, 0.012, 0.004, 0.05), M_LEATHER, coll, smooth=3)


def mat_quilt(name, rgb):
    """棉甲的绗缝：竖条（每 4 厘米一道缝线压暗）+ 布纹。"""
    m = L.mat_cloth(name, rgb, fold=0.3, weave=300.0)
    nt, p = L._bsdf(m)
    base = p.inputs["Base Color"].links[0].from_socket
    tc = nt.nodes.new("ShaderNodeTexCoord")
    wave = nt.nodes.new("ShaderNodeTexWave")
    wave.wave_type = "BANDS"
    wave.bands_direction = "X"
    wave.inputs["Scale"].default_value = 16.0
    wave.inputs["Distortion"].default_value = 0.8
    nt.links.new(tc.outputs["Object"], wave.inputs["Vector"])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.0
    ramp.color_ramp.elements[1].position = 0.12
    ramp.color_ramp.elements[0].color = (0.7, 0.7, 0.7, 1)
    ramp.color_ramp.elements[1].color = (1, 1, 1, 1)
    nt.links.new(wave.outputs["Fac"], ramp.inputs["Fac"])
    mul = nt.nodes.new("ShaderNodeMix")
    mul.data_type = "RGBA"
    mul.blend_type = "MULTIPLY"
    mul.inputs["Factor"].default_value = 1.0
    nt.links.new(base, mul.inputs[6])
    nt.links.new(ramp.outputs["Color"], mul.inputs[7])
    nt.links.new(mul.outputs[2], p.inputs["Base Color"])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.5
    nt.links.new(wave.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], p.inputs["Normal"])
    return m


def make_gambeson(name, rgb, under, coll=None, mat=None):
    """棉甲（民兵）：脖子到大腿中、袖子到小臂，厚 2.5 厘米，盖在裤子外面。mat 给了就用它（国色绗缝）。"""
    bvh = L.bvh_of(under) if under else None
    m = mat or mat_quilt(name + "_m", rgb)

    def keep(f, cos):
        return all(0.66 <= c.z <= 1.55 and abs(c.x) <= 0.55 for c in cos)

    return L.shell(BODY, name, keep, lambda co, n: fit_out(bvh, co, n, 0.024, 0.01), m, coll, smooth=8)


def make_tunic(name, rgb, coll=None, mat=None):
    """短袖布衫（弓手）：在游侠皮背心里面。mat 给了就用它（国色短衫）。"""
    m = mat or L.mat_cloth(name + "_m", rgb, fold=0.32)

    def keep(f, cos):
        return all(0.74 <= c.z <= 1.53 and abs(c.x) <= 0.36 for c in cos)

    return L.shell(BODY, name, keep, lambda co, n: 0.01, m, coll, smooth=6)


def make_surcoat_top(name, mail, coll=None):
    """罩袍上半身（无袖）：从胸到胯，推到锁甲外面 1.2 厘米。"""
    bvh = L.bvh_of([mail])
    names = vg_names(BODY)

    def keep(f, cos):
        if not all(0.95 <= c.z <= 1.50 and abs(c.x) <= 0.235 for c in cos):
            return False
        # 前面领口低一点
        for c in cos:
            if c.y < -0.02 and c.z > 1.455:
                return False
        return True

    return L.shell(BODY, name, keep, lambda co, n: fit_out(bvh, co, n, 0.045, 0.012), M_TEAM, coll, smooth=8)


def ring_radius(objs, z, ang, half=0.06, band=0.035, cy=0.02):
    """某高度、某方位上一圈东西离中心多远（找最外面的顶点）。"""
    best = 0.0
    for o in objs:
        mw = o.matrix_world
        for v in o.data.vertices:
            p = mw @ v.co
            if abs(p.z - z) > band:
                continue
            a = math.atan2(p.y - cy, p.x)
            d = (a - ang + math.pi) % (2 * math.pi) - math.pi
            if abs(d) < half:
                r = math.hypot(p.x, p.y - cy)
                if r > best:
                    best = r
    return best


def make_skirt(name, under, ztop=1.00, zbot=0.47, zslit=0.84, cols=32, rows=7, coll=None, cy=0.02):
    """罩袍下摆：从胯往下到膝盖下，前后开衩（腿迈开不撕扯）；半径按里面那层（锁甲 / 裤子）一圈圈量出来再放宽。
    左半边跟左大腿、右半边跟右大腿，越往下越跟腿，最上面跟骨盆。"""
    bm = bmesh.new()
    zs = [ztop + (zbot - ztop) * r / (rows - 1) for r in range(rows)]
    # 列：从正前方（-y，角 -90°）绕一圈；正前 / 正后各留一条缝（两列重合）
    angs = []
    for c in range(cols + 1):
        angs.append(-math.pi / 2 + 2 * math.pi * c / cols)
    rad = []
    prev = None
    for r, z in enumerate(zs):
        ring = []
        for c in range(cols):
            a = angs[c]
            rr = ring_radius(under, z, a, cy=cy) + 0.008 + 0.014 * r
            ring.append(max(rr, 0.12))
        # 抹匀 + 往下只能越来越宽（布往下垂开）
        for _ in range(3):
            ring = [(ring[(c - 1) % cols] + 2 * ring[c] + ring[(c + 1) % cols]) / 4 for c in range(cols)]
        if prev:
            ring = [max(ring[c], prev[c] + 0.006) for c in range(cols)]
        prev = ring
        rad.append(ring)
    back = cols // 2
    verts = []
    for r, z in enumerate(zs):
        row = []
        for c in range(cols + 1):
            cc = c % cols
            a = angs[c]
            rr = rad[r][cc]
            row.append(bm.verts.new((rr * math.cos(a), cy + rr * math.sin(a), z)))
        verts.append(row)
    # 后缝：第 back 列复制一份（下半段左右分开）
    back2 = []
    for r in range(rows):
        back2.append(bm.verts.new(verts[r][back].co))
    uv_data = []
    for r in range(rows - 1):
        for c in range(cols):
            a, b = c, c + 1
            va, vb = verts[r][a], verts[r][b]
            wa, wb = verts[r + 1][a], verts[r + 1][b]
            if c == back:   # 后缝右边那半用复制的列
                va, wa = back2[r], back2[r + 1]
            f = bm.faces.new((va, vb, wb, wa))
            f.material_index = 1 if r == rows - 2 else 0
            uv_data.append((f, [(c / cols, 1 - r / (rows - 1)), ((c + 1) / cols, 1 - r / (rows - 1)), ((c + 1) / cols, 1 - (r + 1) / (rows - 1)), (c / cols, 1 - (r + 1) / (rows - 1))]))
    # 开衩以上：缝两边焊起来（前缝：第 0 列和第 cols 列；后缝：back 列和复制列）
    weld = {}
    for r, z in enumerate(zs):
        if z > zslit:
            weld[verts[r][cols]] = verts[r][0]
            weld[back2[r]] = verts[r][back]
    bmesh.ops.weld_verts(bm, targetmap=weld)
    uvl = bm.loops.layers.uv.new("UVMap")
    for f, uvs in uv_data:
        if f.is_valid:
            for lp, uv in zip(f.loops, uvs):
                lp[uvl].uv = uv
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(M_TEAM)
    me.materials.append(M_TRIM)
    for p in me.polygons:
        p.use_smooth = True
    o = L.link(bpy.data.objects.new(name, me), coll)
    # 权重
    vgp = o.vertex_groups.new(name="pelvis")
    vgl = o.vertex_groups.new(name="thigh_l")
    vgr = o.vertex_groups.new(name="thigh_r")
    for v in me.vertices:
        t = (ztop - v.co.z) / (ztop - zbot)
        wt = 0.88 * min(1.0, max(0.0, (t - 0.12) / 0.7)) ** 1.2
        x = v.co.x
        if abs(x) < 0.02 and v.co.z > zslit:   # 开衩以上正中间：两条腿各一半
            vgl.add([v.index], wt * 0.5, "REPLACE")
            vgr.add([v.index], wt * 0.5, "REPLACE")
        elif x >= 0:
            vgl.add([v.index], wt, "REPLACE")
        else:
            vgr.add([v.index], wt, "REPLACE")
        vgp.add([v.index], 1.0 - wt, "REPLACE")
    L.solidify(o, 0.006)
    return o


def make_belt(name, z, objs_under, coll=None, cy=0.02):
    prof = []
    rr = []
    for k in range(24):
        a = 2 * math.pi * k / 24
        rr.append(ring_radius(objs_under, z, a, cy=cy, band=0.03) + 0.008)
    # 用平均椭圆
    rx = (rr[0] + rr[12]) / 2
    ry = (rr[6] + rr[18]) / 2
    o = L.lathe(name, [(rx, ry, z - 0.022), (rx + 0.004, ry + 0.004, z), (rx, ry, z + 0.022)], 28, M_LEATHER, coll, close_top=False)
    o.location = (0, cy, 0)
    L.apply_tf(o)
    L.weight_all(o, "pelvis")
    # 带扣
    bk = L.box(name + "_buckle", (0.045, 0.012, 0.04), M_BRASS, coll)
    bk.location = (0, cy - ry - 0.008, z)
    L.apply_tf(bk)
    L.weight_all(bk, "pelvis")
    return [o, bk]


def helm_kettle(name, coll=None):
    zb = EYE_Z + 0.045
    H = HTOP + 0.03 - zb
    rx, ry = HRX + 0.024, HRY + 0.022
    prof = []
    for k in range(8):
        t = k / 7
        s = math.cos(t * math.pi / 2) ** 0.75
        prof.append((rx * s, ry * s, zb + H * math.sin(t * math.pi / 2)))
    prof[-1] = (0.0, 0.0, prof[-1][2])
    dome = L.lathe(name + "_dome", prof, 24, M_STEEL, coll)
    brim = L.lathe(name + "_brim", [(rx, ry, zb), (rx + 0.04, ry + 0.04, zb - 0.012), (rx + 0.085, ry + 0.085, zb - 0.04)], 32, M_STEEL, coll, close_top=False)
    band = L.lathe(name + "_band", [(rx + 0.002, ry + 0.002, zb - 0.002), (rx + 0.006, ry + 0.006, zb + 0.012), (rx + 0.002, ry + 0.002, zb + 0.026)], 32, M_STEEL_D, coll, close_top=False)
    out = [dome, brim, band]
    for o in out:
        o.location = (0, HCY, 0)
        L.apply_tf(o)
        L.solidify(o, 0.004)
        L.weight_all(o, "Head")
    return out


def helm_nasal(name, coll=None):
    zb = EYE_Z + 0.04
    H = HTOP + 0.07 - zb
    rx, ry = HRX + 0.022, HRY + 0.02
    prof = []
    for k in range(9):
        t = k / 8
        s = (1 - t) ** 0.55 if k < 8 else 0.0
        prof.append((rx * s, ry * s, zb + H * (1 - (1 - t) ** 1.6)))
    dome = L.lathe(name + "_dome", prof, 32, M_STEEL, coll)
    band = L.lathe(name + "_band", [(rx + 0.003, ry + 0.003, zb - 0.004), (rx + 0.007, ry + 0.007, zb + 0.012), (rx + 0.003, ry + 0.003, zb + 0.028)], 32, M_BRASS, coll, close_top=False)
    out = [dome, band]
    for o in out:
        o.location = (0, HCY, 0)
        L.apply_tf(o)
        L.solidify(o, 0.004)
    # 护鼻
    ny = HCY - ry - 0.004
    nas = L.box(name + "_bar", (0.024, 0.007, 0.085), M_STEEL, coll)
    nas.location = (0, ny, zb - 0.03)
    nas.rotation_euler = (math.radians(-8), 0, 0)
    L.apply_tf(nas)
    out.append(nas)
    for o in out:
        L.weight_all(o, "Head")
    # 护颈锁甲（脸前面开口，下巴以下合拢）
    zc = EYE_Z - 0.075
    up = L.lathe(name + "_aventail_up", [(rx + 0.006, ry + 0.006, zc), (rx + 0.004, ry + 0.004, zb + 0.005)], 28, M_MAIL, coll, close_top=False,
                 arc=(-math.pi / 2 + math.radians(52), -math.pi / 2 + 2 * math.pi - math.radians(52)))
    lo = L.lathe(name + "_aventail_lo", [(0.205, 0.17, 1.445), (0.165, 0.15, 1.50), (rx + 0.008, ry + 0.006, zc)], 28, M_MAIL, coll, close_top=False)
    for o in (up, lo):
        o.location = (0, HCY + 0.012, 0)
        L.apply_tf(o)
        L.solidify(o, 0.005)
        vh = o.vertex_groups.new(name="Head")
        vn = o.vertex_groups.new(name="neck_01")
        vs = o.vertex_groups.new(name="spine_03")
        for v in o.data.vertices:
            wh = min(1.0, max(0.0, (v.co.z - 1.47) / 0.12))
            vh.add([v.index], wh, "REPLACE")
            vn.add([v.index], (1 - wh) * 0.6, "REPLACE")
            vs.add([v.index], (1 - wh) * 0.4, "REPLACE")
        out.append(o)
    return out


def mat_greathelm():
    """平顶大盔：钢 + 眼缝（黑）+ 透气孔 + 铜十字（物体坐标算，物体在原点）。"""
    m = L.mat_metal("greathelm", (0.60, 0.61, 0.62), 0.36, 0.35)
    nt, p = L._bsdf(m)
    base = p.inputs["Base Color"].links[0].from_socket
    tc = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(tc.outputs["Object"], sep.inputs[0])

    def node_math(op, a, b=None, v2=None):
        n = nt.nodes.new("ShaderNodeMath")
        n.operation = op
        if isinstance(a, float):
            n.inputs[0].default_value = a
        else:
            nt.links.new(a, n.inputs[0])
        if b is not None:
            if isinstance(b, float):
                n.inputs[1].default_value = b
            else:
                nt.links.new(b, n.inputs[1])
        return n.outputs[0]

    def band(val, c, half):
        # |val - c| < half → 1
        d = node_math("ABSOLUTE", node_math("SUBTRACT", val, c))
        return node_math("LESS_THAN", d, half)

    x, y, z = sep.outputs[0], sep.outputs[1], sep.outputs[2]
    front = node_math("LESS_THAN", y, HCY - 0.05)
    ax = node_math("ABSOLUTE", x)
    slit = node_math("MULTIPLY", node_math("MULTIPLY", band(z, EYE_Z + 0.004, 0.011), front),
                     node_math("MULTIPLY", node_math("GREATER_THAN", ax, 0.016), node_math("LESS_THAN", ax, 0.105)))
    # 透气孔：右下一片小圆点
    vor = nt.nodes.new("ShaderNodeTexVoronoi")
    vor.inputs["Scale"].default_value = 55.0
    vor.inputs["Randomness"].default_value = 0.0
    nt.links.new(tc.outputs["Object"], vor.inputs["Vector"])
    dots = node_math("LESS_THAN", vor.outputs["Distance"], 0.22)
    region = node_math("MULTIPLY", node_math("MULTIPLY", band(x, -0.06, 0.035), band(z, EYE_Z - 0.06, 0.03)), front)
    holes = node_math("MULTIPLY", dots, region)
    dark = node_math("MAXIMUM", slit, holes)
    cross = node_math("MULTIPLY", node_math("MAXIMUM", node_math("MULTIPLY", node_math("LESS_THAN", ax, 0.014), node_math("GREATER_THAN", z, EYE_Z + 0.015)),
                                            node_math("MULTIPLY", band(z, EYE_Z + 0.026, 0.008), node_math("LESS_THAN", ax, 0.11))), front)
    mixb = nt.nodes.new("ShaderNodeMix")
    mixb.data_type = "RGBA"
    nt.links.new(cross, mixb.inputs["Factor"])
    nt.links.new(base, mixb.inputs[6])
    mixb.inputs[7].default_value = (0.75, 0.56, 0.24, 1)
    mixd = nt.nodes.new("ShaderNodeMix")
    mixd.data_type = "RGBA"
    nt.links.new(dark, mixd.inputs["Factor"])
    nt.links.new(mixb.outputs[2], mixd.inputs[6])
    mixd.inputs[7].default_value = (0.005, 0.005, 0.005, 1)
    nt.links.new(mixd.outputs[2], p.inputs["Base Color"])
    met = node_math("SUBTRACT", 1.0, dark)
    nt.links.new(met, p.inputs["Metallic"])
    return m


M_GREAT = mat_greathelm()


def helm_great(name, crown=False, coll=None):
    rx, ry = HRX + 0.034, HRY + 0.032
    zb = 1.535
    prof = [(rx * 1.02, ry * 1.02, zb), (rx, ry, zb + 0.03), (rx, ry, HTOP - 0.04), (rx * 0.97, ry * 0.97, HTOP + 0.005), (rx * 0.86, ry * 0.86, HTOP + 0.028), (0.0, 0.0, HTOP + 0.034)]
    o = L.lathe(name + "_helm", prof, 36, M_GREAT, coll)
    o.location = (0, HCY - 0.004, 0)
    L.apply_tf(o)
    L.solidify(o, 0.004)
    L.weight_all(o, "Head")
    out = [o]
    if crown:
        cz = HTOP - 0.02
        c = L.lathe(name + "_crown", [(rx + 0.006, ry + 0.006, cz - 0.012), (rx + 0.01, ry + 0.01, cz), (rx + 0.006, ry + 0.006, cz + 0.016)], 36, M_GOLD, coll, close_top=False)
        c.location = (0, HCY - 0.004, 0)
        L.apply_tf(c)
        L.solidify(c, 0.004)
        L.weight_all(c, "Head")
        out.append(c)
        for k in range(8):
            a = 2 * math.pi * k / 8
            sp = L.lathe(name + "_pt%d" % k, [(0.014, 0.008, 0.0), (0.0, 0.0, 0.04)], 4, M_GOLD, coll)
            sp.location = ((rx + 0.008) * math.cos(a), HCY - 0.004 + (ry + 0.008) * math.sin(a), cz + 0.012)
            sp.rotation_euler = (0, 0, a + math.pi / 2)
            L.apply_tf(sp)
            L.weight_all(sp, "Head")
            out.append(sp)
    return out


def helm_cap(name, coll=None):
    """衬帽（布帽）：头顶一层布，后脑盖到耳下。"""
    def keep(f, cos):
        for c in cos:
            if c.z < EYE_Z + 0.045 and not (c.y > HCY - 0.01 and c.z > EYE_Z - 0.06):
                return False
        return True

    o = L.shell(BODY, name + "_cap", keep, lambda co, n: 0.011, M_LINEN, coll, smooth=4)
    # 只留头上的
    return [o]


# ---------------------------------------------------------------- 兵器
def wpn(fname, name, scale, coll):
    got = L.imp(P["wpn"] + "/" + fname)
    o = [x for x in got if x.type == "MESH"][0]
    L.kill([x for x in got if x != o])
    o.name = name
    bpy.context.scene.collection.objects.unlink(o)
    coll.objects.link(o)
    # 先把导入的缩放 / 旋转烤掉，模型单位就是原文件单位
    L.apply_tf(o)
    return o


def recolor(o, mapping):
    """按材质名换材质（盾面换国色木板……）。"""
    for i, m in enumerate(o.data.materials):
        for k, v in mapping.items():
            if m and m.name.split(".")[0] == k:
                o.data.materials[i] = v


WMAT = {"Steel": M_STEEL, "LightSteel": M_STEEL, "DarkSteel": M_STEEL_D, "Gold": M_BRASS, "LightWood": M_WOOD, "DarkWood": L.mat_wood("wood_d", (0.22, 0.13, 0.07)),
        "White": M_LINEN, "Red": M_FLETCH, "DarkBrown": M_LEATHER_D, "Black": M_LEATHER_D, "LightRed": M_LEATHER, }


def fist_frame(side):
    c = K.fist_center(RIG, side)
    ax = K.fist_axis(RIG, side)        # 握柄伸出拳眼的方向（食指那边）
    n = K.palm_normal(RIG, side)       # 手心朝向
    n = (n - ax * n.dot(ax)).normalized()
    return c, ax, n


def kit_sword(coll, scale=0.16):
    o = wpn("Sword.fbx", "sword", 1.0, coll)
    recolor(o, WMAT)
    c, ax, n = fist_frame("r")
    z = ax
    x = n
    y = z.cross(x)
    K.place(o, c + z * 0.42 * scale, x, y, z, scale)
    L.apply_tf(o)
    L.weight_all(o, "hand_r")
    return [o]


def kit_spear(coll, scale=0.26):
    o = wpn("Spear.fbx", "spear", 1.0, coll)
    recolor(o, WMAT)
    c, ax, n = fist_frame("r")
    z = ax
    x = n
    y = z.cross(x)
    K.place(o, c - z * 1.25 * scale, x, y, z, scale)
    L.apply_tf(o)
    L.weight_all(o, "hand_r")
    return [o]


def kit_lance(coll):
    """骑枪：3.6 米，手前 3 米；握把后面一个护手盘；国色螺旋条纹（alpha）+ 枪尖钢。"""
    c, ax, n = fist_frame("r")
    pts = [c - ax * 0.62, c - ax * 0.1, c + ax * 0.1, c + ax * 1.2, c + ax * 2.6, c + ax * 2.86]
    rad = [0.032, 0.036, 0.04, 0.034, 0.024, 0.02]
    shaft = L.tube("lance_shaft", pts, rad, 10, M_TEAM_WOOD, coll)
    # 条纹：一半的面换木色
    for p in shaft.data.polygons:
        cc = p.center
        t = (cc - c).dot(ax)
        ang = math.atan2((cc - c).dot(n), (cc - c).dot(ax.cross(n)))
        if math.sin(t * 9.0 + ang) > 0:
            p.material_index = 1
    shaft.data.materials.append(M_WOOD)
    vp = L.lathe("lance_vamp", [(0.0, 0.0, 0.0), (0.06, 0.06, 0.03), (0.1, 0.1, 0.16), (0.035, 0.035, 0.18)], 16, M_STEEL, coll, close_top=False)
    tip = L.lathe("lance_tip", [(0.024, 0.024, 0.0), (0.03, 0.03, 0.03), (0.0, 0.0, 0.26)], 8, M_STEEL, coll)
    for o, at in ((vp, c + ax * 0.12), (tip, c + ax * 2.84)):
        q = Vector((0, 0, 1)).rotation_difference(ax)
        o.matrix_world = Matrix.Translation(at) @ q.to_matrix().to_4x4()
        L.apply_tf(o)
    out = [shaft, vp, tip]
    # 小旗（国色，挂在枪尖下）
    up = -n
    fl = L.box("lance_pennon", (0.006, 0.36, 0.2), M_TEAM, coll)
    fl.matrix_world = Matrix.Translation(c + ax * 2.35 + up * 0.13) @ Matrix((ax.cross(up), ax, up)).transposed().to_4x4()
    L.apply_tf(fl)
    out.append(fl)
    for o in out:
        L.weight_all(o, "hand_r")
    return out


def kit_shield(coll, kind, scale=None):
    if kind == "heater":
        o = wpn("Shield_Heater.fbx", "shield", 1.0, coll)
        s = scale or 0.30
    else:
        o = wpn("Shield_Round.fbx", "shield", 1.0, coll)
        s = scale or 0.37
    recolor(o, dict(WMAT, LightWood=M_TEAM_WOOD))
    c, ax, n = fist_frame("l")
    la = L.bone_head(RIG, "lowerarm_l")
    hl = L.bone_head(RIG, "hand_l")
    z = ax              # 盾顶朝拳眼（拇指）那边
    y = n               # 盾背（模型 +y）朝手心那边——盾面朝手背
    x = y.cross(z)
    back = 0.30 if kind == "heater" else 0.37
    pos = la.lerp(hl, 0.58) - n * (0.045 + back * s * 0.75)
    K.place(o, pos, x, y, z, s)
    L.apply_tf(o)
    L.weight_all(o, "lowerarm_l")
    return [o]


def kit_scabbard(coll):
    """左胯的剑鞘（挂在骨盆上）。"""
    top = Vector((0.17, -0.02, 0.98))
    bot = Vector((0.24, 0.12, 0.30))
    sc = L.tube("scabbard", [top, top.lerp(bot, 0.5), bot], [0.026, 0.024, 0.02], 8, M_LEATHER_D, coll)
    hilt = L.tube("scab_hilt", [top + (top - bot).normalized() * 0.02, top + (top - bot).normalized() * 0.2], 0.016, 6, M_LEATHER, coll)
    pom = L.lathe("scab_pom", [(0.0, 0.0, -0.025), (0.028, 0.028, 0.0), (0.0, 0.0, 0.025)], 8, M_BRASS, coll)
    pom.location = top + (top - bot).normalized() * 0.22
    L.apply_tf(pom)
    guard = L.box("scab_guard", (0.11, 0.022, 0.02), M_STEEL_D, coll)
    guard.location = top + (top - bot).normalized() * 0.015
    L.apply_tf(guard)
    out = [sc, hilt, pom, guard]
    for o in out:
        L.weight_all(o, "pelvis")
    return out


def kit_dagger(coll):
    """右胯的匕首（刃朝下，挂在骨盆上）。"""
    o = wpn("Dagger.fbx", "dagger", 1.0, coll)
    recolor(o, WMAT)
    s = 0.12
    z = Vector((0.12, 0.08, -1.0)).normalized()     # 刃尖朝下、稍往后
    x = Vector((0.0, 1.0, 0.0))
    x = (x - z * x.dot(z)).normalized()            # 护手前后方向
    y = z.cross(x)
    K.place(o, Vector((-0.175, 0.03, 0.93)), x, y, z, s)
    L.apply_tf(o)
    L.weight_all(o, "pelvis")
    return [o]


BOW_INFO = {}


def kit_bow(coll):
    """弓（左手）：模型的长轴 z、弦在 +x 那边；把模型自带的弦（White）删掉，换成自己做的三段弦，中点挂 bowstring 骨（拉弓时跟右手走）。"""
    o = wpn("Bow_Wooden.fbx", "bow", 1.0, coll)
    # 删原弦
    bm = bmesh.new()
    bm.from_mesh(o.data)
    wi = [i for i, m in enumerate(o.data.materials) if m.name.split(".")[0] == "White"]
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index in wi], context="FACES")
    bm.to_mesh(o.data)
    bm.free()
    recolor(o, WMAT)
    s = 0.31
    c, ax, n = fist_frame("l")
    dfin = (L.bone_head(RIG, "hand_l") - L.bone_head(RIG, "lowerarm_l")).normalized()   # 手臂方向（指向靶子）
    z = ax                                  # 弓的长轴顺着握拳的洞
    x = -(dfin - z * dfin.dot(z)).normalized()   # 模型 +x（弦那边）朝身体
    y = z.cross(x)
    grip = Vector((0.02, 0.0, 0.0))
    M = Matrix((x, y, z)).transposed()
    pos = c - M @ (grip * s)
    K.place(o, pos, x, y, z, s)
    L.apply_tf(o)
    L.weight_all(o, "hand_l")
    # 弦：上梢 → 中点 → 下梢
    tip_t = pos + M @ (Vector((1.015, 0, 2.549)) * s)
    tip_b = pos + M @ (Vector((1.015, 0, -2.549)) * s)
    mid = (tip_t + tip_b) * 0.5
    st = L.tube("bowstring", [tip_t, tip_t.lerp(mid, 0.5), mid, mid.lerp(tip_b, 0.5), tip_b], 0.0022, 4, M_STRING, coll)
    vh = st.vertex_groups.new(name="hand_l")
    vb = st.vertex_groups.new(name="bowstring")
    span = (tip_t - tip_b).length
    for v in st.data.vertices:
        d = abs((v.co - mid).dot((tip_t - tip_b).normalized())) / (span * 0.5)   # 0 中点 → 1 梢
        wb = max(0.0, 1.0 - d)
        vb.add([v.index], wb, "REPLACE")
        vh.add([v.index], 1.0 - wb, "REPLACE")
    BOW_INFO.update(mid=mid, tip_t=tip_t, tip_b=tip_b, grip=c, out=-x)
    return [o, st]


def kit_quiver(coll):
    """背上的箭袋（右肩后斜挎）+ 六支露出羽毛的箭；第七支挂 arrow 骨（射箭时从这里抽出来）。"""
    top = Vector((-0.11, 0.20, 1.47))
    bot = Vector((0.03, 0.23, 0.98))
    d = (top - bot).normalized()
    q = L.tube("quiver", [bot, bot.lerp(top, 0.5), top], [0.052, 0.058, 0.062], 10, M_LEATHER, coll)
    rim = L.lathe("quiver_rim", [(0.064, 0.064, -0.012), (0.068, 0.068, 0.0), (0.064, 0.064, 0.012)], 10, M_LEATHER_D, coll, close_top=False)
    rim.matrix_world = Matrix.Translation(top) @ Vector((0, 0, 1)).rotation_difference(d).to_matrix().to_4x4()
    L.apply_tf(rim)
    strap = L.tube("quiver_strap", [top + Vector((0.02, -0.02, 0.0)), Vector((0.14, 0.12, 1.52)), Vector((0.2, 0.0, 1.38)), Vector((0.12, -0.16, 1.2)), Vector((-0.04, -0.17, 1.02)), bot + Vector((0.0, -0.03, 0.0))], 0.012, 4, M_LEATHER_D, coll, caps=False)
    out = [q, rim, strap]
    arrows = []
    a0 = None
    for k in range(7):
        got = L.imp(P["wpn"] + "/Arrow.fbx")
        ar = [x for x in got if x.type == "MESH"][0]
        L.kill([x for x in got if x != ar])
        bpy.context.scene.collection.objects.unlink(ar)
        coll.objects.link(ar)
        L.apply_tf(ar)
        recolor(ar, WMAT)
        # 箭：模型 -y 是箭头，+y 端是箭尾（羽毛）；在箭袋里箭头朝下
        s = 0.29
        off = Vector((math.cos(k * 2.4) * 0.03, math.sin(k * 2.4) * 0.03, 0)) if k < 6 else Vector((0, 0, 0))
        rise = 0.10 + 0.012 * (k % 3) if k < 6 else 0.11
        nock = top + d * rise + off
        yax = d                     # 模型 +y（箭尾方向）→ 朝上出袋
        zax = Vector((1, 0, 0)).cross(yax).normalized()
        xax = yax.cross(zax)
        K.place(ar, nock - yax * (0.04 * s), xax, yax, zax, s)
        L.apply_tf(ar)
        if k < 6:
            L.weight_all(ar, "spine_03")
            arrows.append(ar)
        else:
            L.weight_all(ar, "arrow")
            a0 = ar
            BOW_INFO.update(arrow_nock=nock, arrow_dir=-yax)
    for o in out:
        vs = o.vertex_groups.new(name="spine_03")
        v2 = o.vertex_groups.new(name="spine_02")
        for v in o.data.vertices:
            w = min(1.0, max(0.0, (v.co.z - 1.0) / 0.4))
            vs.add([v.index], 0.3 + 0.7 * w, "REPLACE")
            v2.add([v.index], 0.7 * (1 - w), "REPLACE")
    return out + arrows + [a0]


def make_cape(name, coll=None):
    """披风（领主）：从两肩后面垂到小腿，国色；上面跟 spine_03，往下渐渐跟骨盆。"""
    rows, cols = 10, 14
    bm = bmesh.new()
    vs = []
    for r in range(rows):
        t = r / (rows - 1)
        z = 1.47 - t * (1.47 - 0.42)
        w = 0.21 + 0.09 * t
        yb = 0.13 + 0.12 * t + 0.03 * math.sin(t * math.pi)
        row = []
        for c in range(cols):
            u = c / (cols - 1) * 2 - 1
            x = u * w
            y = yb + 0.05 * (1 - u * u) * (0.4 + t) + (0.0 if r else -0.02)
            row.append(bm.verts.new((x, y, z - 0.02 * u * u * t)))
        vs.append(row)
    uvl = bm.loops.layers.uv.new("UVMap")
    for r in range(rows - 1):
        for c in range(cols - 1):
            f = bm.faces.new((vs[r][c], vs[r + 1][c], vs[r + 1][c + 1], vs[r][c + 1]))
            for lp, (a, b) in zip(f.loops, ((c, r), (c, r + 1), (c + 1, r + 1), (c + 1, r))):
                lp[uvl].uv = (a / (cols - 1), 1 - b / (rows - 1))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(M_TEAM)
    for p in me.polygons:
        p.use_smooth = True
    o = L.link(bpy.data.objects.new(name, me), coll)
    g3 = o.vertex_groups.new(name="spine_03")
    g1 = o.vertex_groups.new(name="spine_01")
    gp = o.vertex_groups.new(name="pelvis")
    for v in me.vertices:
        t = (1.47 - v.co.z) / 1.05
        g3.add([v.index], max(0.0, 1 - t * 2.2), "REPLACE")
        g1.add([v.index], max(0.0, 1 - abs(t - 0.45) * 2.5), "REPLACE")
        gp.add([v.index], max(0.0, (t - 0.3) * 1.4), "REPLACE")
    L.solidify(o, 0.006)
    return o


# ---------------------------------------------------------------- 第八十九包：新盔甲、头盔
def plate2d(name, outline, origin, eu, ev, thick, mat, coll=None):
    """平面轮廓（u, v）挤成薄片：刃、斧头、盔饰。thick 可以是 (u, v) → 厚度 的函数（刃口薄、背厚）。"""
    eu, ev = eu.normalized(), ev.normalized()
    ew = eu.cross(ev).normalized()
    bm = bmesh.new()
    top, bot = [], []
    for (u, v) in outline:
        t = thick(u, v) if callable(thick) else thick
        p = origin + eu * u + ev * v
        top.append(bm.verts.new(p + ew * t / 2))
        bot.append(bm.verts.new(p - ew * t / 2))
    n = len(outline)
    bm.faces.new(top)
    bm.faces.new(list(reversed(bot)))
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((top[j], top[i], bot[i], bot[j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4], ngon_method="EAR_CLIP")
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    o = L.link(bpy.data.objects.new(name, me), coll)
    return o


def orient(o, at, z_to, x_to):
    """局部 z → z_to、局部 x → x_to，放到 at（再烤进网格）。"""
    z_to = z_to.normalized()
    x_to = (x_to - z_to * x_to.dot(z_to)).normalized()
    y_to = z_to.cross(x_to)
    o.matrix_world = Matrix.Translation(at) @ Matrix((x_to, y_to, z_to)).transposed().to_4x4()
    L.apply_tf(o)
    return o


def make_brigandine(name, under, coll=None):
    """布面甲：国色布面、一排排铜钉，从胸到胯，盖在锁甲 / 棉甲外面。"""
    bvh = L.bvh_of(under) if under else None

    def keep(f, cos):
        if not all(0.90 <= c.z <= 1.49 and abs(c.x) <= 0.24 for c in cos):
            return False
        for c in cos:
            if c.y < -0.02 and c.z > 1.44:
                return False
        return True

    return L.shell(BODY, name, keep, lambda co, n: fit_out(bvh, co, n, 0.045, 0.012), M_BRIG, coll, smooth=8)


def make_plates(name, full, under, coll=None):
    """板甲件：护臂（小臂）、上臂甲、肘甲；full 再加护腿（小腿）、腿甲（大腿前面）、护膝、肩甲。都是钢，盖在锁甲外面。"""
    names = vg_names(BODY)
    bvh = L.bvh_of(under) if under else None
    vdom = [L.dominant(v, names) for v in BODY.data.vertices]
    out = []

    def by_group(groups, extra=None):
        def keep(f, cos):
            if not all(vdom[v.index] in groups for v in f.verts):
                return False
            return extra(cos) if extra else True
        return keep

    out.append(L.shell(BODY, name + "_vamb", by_group({"lowerarm_l", "lowerarm_r"}), lambda co, n: fit_out(bvh, co, n, 0.028, 0.01, 0.1), M_PLATE, coll, smooth=6))
    out.append(L.shell(BODY, name + "_rere", by_group({"upperarm_l", "upperarm_r"}), lambda co, n: fit_out(bvh, co, n, 0.03, 0.01, 0.1), M_PLATE, coll, smooth=6))
    # 肘甲：手肘后面一个小圆护片
    for sd, sg in (("l", 1), ("r", -1)):
        el = L.bone_head(RIG, "lowerarm_" + sd)
        cop = L.lathe(name + "_cop" + sd, [(0.055, 0.05, 0.0), (0.045, 0.04, 0.022), (0.0, 0.0, 0.032)], 12, M_PLATE, coll)
        orient(cop, el + Vector((0, 0.035, 0)), Vector((0, 1, 0)), Vector((1, 0, 0)))
        L.solidify(cop, 0.004)
        cop.vertex_groups.new(name="upperarm_" + sd).add(range(len(cop.data.vertices)), 0.5, "REPLACE")
        cop.vertex_groups.new(name="lowerarm_" + sd).add(range(len(cop.data.vertices)), 0.5, "REPLACE")
        out.append(cop)
    if full:
        out.append(L.shell(BODY, name + "_greave", by_group({"calf_l", "calf_r"}, lambda cos: all(c.z > 0.13 for c in cos)),
                           lambda co, n: fit_out(bvh, co, n, 0.034, 0.01, 0.1), M_PLATE, coll, smooth=6))
        out.append(L.shell(BODY, name + "_cuisse", by_group({"thigh_l", "thigh_r"}, lambda cos: all(c.y < 0.01 and c.z < 0.86 for c in cos)),
                           lambda co, n: fit_out(bvh, co, n, 0.034, 0.01, 0.1), M_PLATE, coll, smooth=6))
        for sd in ("l", "r"):
            kn = L.bone_head(RIG, "calf_" + sd)
            pol = L.lathe(name + "_poleyn" + sd, [(0.07, 0.065, 0.0), (0.06, 0.055, 0.03), (0.0, 0.0, 0.045)], 14, M_PLATE, coll)
            orient(pol, kn + Vector((0, -0.04, 0)), Vector((0, -1, 0)), Vector((1, 0, 0)))
            L.solidify(pol, 0.004)
            pol.vertex_groups.new(name="thigh_" + sd).add(range(len(pol.data.vertices)), 0.5, "REPLACE")
            pol.vertex_groups.new(name="calf_" + sd).add(range(len(pol.data.vertices)), 0.5, "REPLACE")
            out.append(pol)
    # 肩甲：肩头一块圆护片（跟上臂走一大半）
    for sd, sg in (("l", 1), ("r", -1)):
        sh = L.bone_head(RIG, "upperarm_" + sd)
        sp = L.lathe(name + "_spaul" + sd, [(0.105, 0.095, 0.0), (0.09, 0.08, 0.04), (0.05, 0.045, 0.065), (0.0, 0.0, 0.072)], 16, M_PLATE, coll)
        orient(sp, sh + Vector((sg * 0.035, 0.0, 0.035)), Vector((sg * 0.55, 0.0, 0.85)), Vector((0, 1, 0)))
        L.solidify(sp, 0.004)
        sp.vertex_groups.new(name="upperarm_" + sd).add(range(len(sp.data.vertices)), 0.7, "REPLACE")
        sp.vertex_groups.new(name="spine_03").add(range(len(sp.data.vertices)), 0.3, "REPLACE")
        out.append(sp)
    return out


def aventail(name, rx, ry, zb, coll=None):
    """护颈锁甲（脸前开口、下巴以下合拢），挂在头盔下沿。"""
    zc = EYE_Z - 0.075
    up = L.lathe(name + "_aventail_up", [(rx + 0.006, ry + 0.006, zc), (rx + 0.004, ry + 0.004, zb + 0.005)], 28, M_MAIL, coll, close_top=False,
                 arc=(-math.pi / 2 + math.radians(52), -math.pi / 2 + 2 * math.pi - math.radians(52)))
    lo = L.lathe(name + "_aventail_lo", [(0.205, 0.17, 1.445), (0.165, 0.15, 1.50), (rx + 0.008, ry + 0.006, zc)], 28, M_MAIL, coll, close_top=False)
    out = []
    for o in (up, lo):
        o.location = (0, HCY + 0.012, 0)
        L.apply_tf(o)
        L.solidify(o, 0.005)
        vh = o.vertex_groups.new(name="Head")
        vn = o.vertex_groups.new(name="neck_01")
        vs = o.vertex_groups.new(name="spine_03")
        for v in o.data.vertices:
            wh = min(1.0, max(0.0, (v.co.z - 1.47) / 0.12))
            vh.add([v.index], wh, "REPLACE")
            vn.add([v.index], (1 - wh) * 0.6, "REPLACE")
            vs.add([v.index], (1 - wh) * 0.4, "REPLACE")
        out.append(o)
    return out


def helm_bascinet(name, coll=None):
    """尖顶盔：盔顶尖、略往后翘，下沿挂护颈锁甲。"""
    zb = EYE_Z + 0.035
    H = HTOP + 0.11 - zb
    rx, ry = HRX + 0.024, HRY + 0.022
    prof = []
    for k in range(10):
        t = k / 9
        s = (1 - t) ** 0.65 if k < 9 else 0.0
        prof.append((rx * s, ry * s, zb + H * (1 - (1 - t) ** 1.7)))
    dome = L.lathe(name + "_dome", prof, 32, M_STEEL, coll)
    dome.location = (0, HCY, 0)
    L.apply_tf(dome)
    for v in dome.data.vertices:
        tz = max(0.0, (v.co.z - zb) / H)
        v.co.y += 0.035 * tz * tz
    L.solidify(dome, 0.004)
    L.weight_all(dome, "Head")
    return [dome] + aventail(name, rx, ry, zb, coll)


def helm_nasal_plain(name, coll=None):
    """护鼻盔（不带护颈：底下是锁甲头巾）。"""
    zb = EYE_Z + 0.04
    H = HTOP + 0.07 - zb
    rx, ry = HRX + 0.034, HRY + 0.032
    prof = []
    for k in range(9):
        t = k / 8
        s = (1 - t) ** 0.55 if k < 8 else 0.0
        prof.append((rx * s, ry * s, zb + H * (1 - (1 - t) ** 1.6)))
    dome = L.lathe(name + "_dome", prof, 32, M_STEEL, coll)
    band = L.lathe(name + "_band", [(rx + 0.003, ry + 0.003, zb - 0.004), (rx + 0.007, ry + 0.007, zb + 0.012), (rx + 0.003, ry + 0.003, zb + 0.028)], 32, M_STEEL_D, coll, close_top=False)
    out = [dome, band]
    for o in out:
        o.location = (0, HCY, 0)
        L.apply_tf(o)
        L.solidify(o, 0.004)
    nas = L.box(name + "_bar", (0.024, 0.007, 0.085), M_STEEL, coll)
    nas.location = (0, HCY - ry - 0.004, zb - 0.03)
    nas.rotation_euler = (math.radians(-8), 0, 0)
    L.apply_tf(nas)
    out.append(nas)
    for o in out:
        L.weight_all(o, "Head")
    return out


def helm_coif(name, coll=None):
    """锁甲头巾：盖住头顶、两颊、下巴、脖子，脸前开一个口。"""
    def keep(f, cos):
        for c in cos:
            if c.z < 1.45:
                return False
            if c.y < HCY - 0.03 and abs(c.x) < 0.066 and EYE_Z - 0.13 < c.z < EYE_Z + 0.035:
                return False
        return True

    o = L.shell(BODY, name + "_coif", keep, lambda co, n: 0.017, M_MAIL, coll, smooth=6)
    return [o]


def crest(name, coll=None):
    """平顶大盔上的国色扇形盔饰（前后一片）。"""
    o = plate2d(name + "_crest", [(-0.11, 0.0), (0.12, 0.0), (0.11, 0.08), (0.03, 0.15), (-0.06, 0.13), (-0.11, 0.06)],
                Vector((0, HCY + 0.01, HTOP + 0.026)), Vector((0, 1, 0)), Vector((0, 0, 1)), 0.008, M_TEAM, coll)
    base = L.box(name + "_crestbase", (0.02, 0.2, 0.016), M_BRASS, coll)
    base.location = (0, HCY + 0.01, HTOP + 0.028)
    L.apply_tf(base)
    for x in (o, base):
        L.weight_all(x, "Head")
    return [o, base]


# ---------------------------------------------------------------- 第八十九包：新兵器
def edge_dir(n, ax):
    """握着长柄时，砍下去的方向（刃口朝这边）= 手心方向 × 柄的方向。"""
    return n.cross(ax).normalized()


def taper(u0, t0=0.012, t1=0.0025, k=0.07):
    """刃：离柄越远越薄（刃口）。"""
    def f(u, v):
        return max(t1, t0 - max(0.0, abs(u) - u0) * k)
    return f


def kit_pike(coll):
    """长枪：5.1 米（尾 1.25 米在右手后面），菱形柳叶枪头 + 两条铁舌 + 铁尾箍。"""
    c, ax, n = fist_frame("r")
    e = edge_dir(n, ax)
    top = c + ax * 3.55
    shaft = L.tube("pike_shaft", [c - ax * 1.25, c + ax * 0.5, c + ax * 2.2, top], [0.019, 0.018, 0.016, 0.015], 8, M_WOOD, coll)
    head = L.lathe("pike_head", [(0.017, 0.017, 0.0), (0.02, 0.02, 0.06), (0.028, 0.009, 0.11), (0.0, 0.0, 0.3)], 4, M_STEEL, coll)
    orient(head, top, ax, e)
    out = [shaft, head]
    for sg in (1, -1):
        lg = L.box("pike_langet", (0.007, 0.004, 0.42), M_STEEL_D, coll)
        orient(lg, top - ax * 0.2 + e * sg * 0.017, ax, e)
        out.append(lg)
    fer = L.lathe("pike_ferrule", [(0.02, 0.02, 0.0), (0.021, 0.021, 0.06), (0.019, 0.019, 0.07)], 8, M_STEEL_D, coll)
    orient(fer, c - ax * 1.26, ax, e)
    out.append(fer)
    for o in out:
        L.weight_all(o, "hand_r")
    return out


def kit_halberd(coll):
    """戟：2.35 米；右手离尾 0.75 米；斧刃朝「砍」的方向，背后一个钩，顶上一根尖刺。"""
    c, ax, n = fist_frame("r")
    e = edge_dir(n, ax)
    shaft = L.tube("hal_shaft", [c - ax * 0.75, c + ax * 0.4, c + ax * 1.31], [0.018, 0.017, 0.016], 8, M_WOOD, coll)
    blade = plate2d("hal_blade", [(0.015, 0.98), (0.07, 0.95), (0.17, 0.89), (0.215, 0.99), (0.226, 1.12), (0.20, 1.24), (0.10, 1.22), (0.015, 1.25)],
                    c, e, ax, taper(0.06), M_STEEL, coll)
    hook = plate2d("hal_hook", [(-0.015, 1.06), (-0.015, 1.18), (-0.06, 1.15), (-0.14, 1.07), (-0.06, 1.10)], c, e, ax, taper(0.05, 0.01, 0.003, 0.05), M_STEEL, coll)
    spike = L.lathe("hal_spike", [(0.016, 0.016, 0.0), (0.02, 0.012, 0.05), (0.0, 0.0, 0.32)], 4, M_STEEL, coll)
    orient(spike, c + ax * 1.30, ax, e)
    sock = L.lathe("hal_socket", [(0.021, 0.021, 0.0), (0.023, 0.023, 0.3), (0.02, 0.02, 0.31)], 8, M_STEEL_D, coll)
    orient(sock, c + ax * 0.97, ax, e)
    out = [shaft, blade, hook, spike, sock]
    for o in out:
        L.weight_all(o, "hand_r")
    return out


def kit_daneaxe(coll):
    """长柄斧：1.6 米；右手离尾 0.55 米；新月形斧刃（下面带胡子）。"""
    c, ax, n = fist_frame("r")
    e = edge_dir(n, ax)
    shaft = L.tube("axe_shaft", [c - ax * 0.55, c + ax * 0.3, c + ax * 1.06], [0.018, 0.017, 0.016], 8, M_WOOD, coll)
    blade = plate2d("axe_blade", [(0.012, 0.86), (0.05, 0.875), (0.11, 0.80), (0.20, 0.755), (0.245, 0.86), (0.255, 0.98), (0.225, 1.10), (0.13, 1.10),
                                  (0.055, 1.035), (0.012, 1.05)], c, e, ax, taper(0.05, 0.014, 0.0025, 0.07), M_STEEL, coll)
    eye = L.lathe("axe_eye", [(0.024, 0.024, 0.0), (0.026, 0.026, 0.2), (0.022, 0.022, 0.21)], 8, M_STEEL_D, coll)
    orient(eye, c + ax * 0.86, ax, e)
    out = [shaft, blade, eye]
    for o in out:
        L.weight_all(o, "hand_r")
    return out


def kit_hammer(coll):
    """单手战锤：0.75 米；方锤头 + 背后一根弯刺 + 顶刺；握把缠皮。"""
    c, ax, n = fist_frame("r")
    e = edge_dir(n, ax)
    shaft = L.tube("ham_shaft", [c - ax * 0.13, c + ax * 0.3, c + ax * 0.6], [0.015, 0.014, 0.013], 8, M_WOOD, coll)
    grip = L.tube("ham_grip", [c - ax * 0.12, c + ax * 0.1], 0.018, 8, M_LEATHER_D, coll)
    hc = c + ax * 0.56
    face = L.box("ham_face", (0.05, 0.05, 0.05), M_STEEL, coll)
    orient(face, hc + e * 0.04, ax, e)
    spike = plate2d("ham_spike", [(0.0, -0.022), (0.06, -0.012), (0.13, 0.012), (0.05, 0.016), (0.0, 0.022)], hc, -e, ax, 0.016, M_STEEL, coll)
    top = L.lathe("ham_top", [(0.014, 0.014, 0.0), (0.0, 0.0, 0.12)], 4, M_STEEL, coll)
    orient(top, c + ax * 0.6, ax, e)
    lg = L.box("ham_langet", (0.006, 0.03, 0.22), M_STEEL_D, coll)
    orient(lg, c + ax * 0.45, ax, e)
    out = [shaft, grip, face, spike, top, lg]
    for o in out:
        L.weight_all(o, "hand_r")
    return out


def kit_gsword(coll):
    """双手大剑：素材的大剑（1.35 米），右手握在护手下面，左手在下面握柄尾。"""
    o = wpn("Sword_Big.fbx", "gsword", 1.0, coll)
    recolor(o, WMAT)
    s = 0.21
    c, ax, n = fist_frame("r")
    z = ax
    x = edge_dir(n, ax)          # 刃（护手）朝「砍」的方向：跟斧、戟同一个约定（刃 = 手心 × 柄）
    y = z.cross(x)
    K.place(o, c - z * (1.0 * s), x, y, z, s)
    L.apply_tf(o)
    L.weight_all(o, "hand_r")
    return [o]


def kit_javelins(coll):
    """标枪：右手一支（1.7 米，铁头），左手再握两支。"""
    out = []

    def jav(name, c, ax, n, back, fwd, bone):
        e = edge_dir(n, ax)
        sh = L.tube(name + "_shaft", [c - ax * back, c + ax * fwd], [0.011, 0.01], 6, M_WOOD, coll)
        hd = L.lathe(name + "_head", [(0.011, 0.011, 0.0), (0.014, 0.014, 0.03), (0.0, 0.0, 0.16)], 4, M_STEEL, coll)
        orient(hd, c + ax * fwd, ax, e)
        for o in (sh, hd):
            L.weight_all(o, bone)
            out.append(o)

    c, ax, n = fist_frame("r")
    jav("jav_r", c, ax, n, 0.55, 0.98, "hand_r")
    c, ax, n = fist_frame("l")
    sd = ax.cross(n).normalized()
    for k, off in enumerate((0.013, -0.013)):
        jav("jav_l%d" % k, c + sd * off + n * 0.004, ax, n, 0.5, 1.0, "hand_l")
    return out


def kit_backshield(coll):
    """背上斜挎的圆盾（国色盾面朝外）。"""
    o = wpn("Shield_Round.fbx", "backshield", 1.0, coll)
    recolor(o, dict(WMAT, LightWood=M_TEAM_WOOD))
    s = 0.33
    y = Vector((0, -1, 0.12)).normalized()      # 盾背（模型 +y）朝身体
    z = Vector((0.25, 0, 1)).normalized()
    z = (z - y * z.dot(y)).normalized()
    x = y.cross(z)
    K.place(o, Vector((0.02, 0.25, 1.16)), x, y, z, s)
    L.apply_tf(o)
    L.weight_all(o, "spine_03")
    return [o]


def kit_pavise(coll):
    """大盾（pavise）：背上，0.56 × 1.02 米，国色木板 + 中间一道白漆 + 木框，上沿往后靠一点。"""
    cen = Vector((0.0, 0.255, 1.13))
    up = Vector((0, 0.14, 1)).normalized()
    out_ = Vector((0, 1, 0))
    out_ = (out_ - up * out_.dot(up)).normalized()
    side = out_.cross(up)          # 右手系（x = y × z），不然烤进网格会镜像、法线翻过去
    face = L.box("pav_face", (0.56, 0.026, 1.02), M_TEAM_WOOD, coll)
    stripe = L.box("pav_stripe", (0.13, 0.03, 1.0), M_FLETCH, coll)
    out = [face, stripe]
    M3 = Matrix((side, out_, up)).transposed()
    face.matrix_world = Matrix.Translation(cen) @ M3.to_4x4()
    stripe.matrix_world = Matrix.Translation(cen + out_ * 0.004) @ M3.to_4x4()
    for sg in (1, -1):
        fr = L.box("pav_frame", (0.03, 0.034, 1.04), M_WOOD, coll)
        fr.matrix_world = Matrix.Translation(cen + side * sg * 0.28) @ M3.to_4x4()
        out.append(fr)
    for sg in (1, -1):
        fr = L.box("pav_frame", (0.58, 0.034, 0.03), M_WOOD, coll)
        fr.matrix_world = Matrix.Translation(cen + up * sg * 0.51) @ M3.to_4x4()
        out.append(fr)
    for o in out:
        L.apply_tf(o)
        L.weight_all(o, "spine_03")
    return out


def kit_boltcase(coll):
    """右胯后面的弩矢筒，露出几支弩矢的尾羽。"""
    top = Vector((-0.2, 0.06, 1.0))
    bot = Vector((-0.23, 0.10, 0.74))
    d = (top - bot).normalized()
    case = L.tube("boltcase", [bot, top], [0.045, 0.05], 8, M_LEATHER, coll)
    rim = L.lathe("boltcase_rim", [(0.052, 0.052, -0.012), (0.056, 0.056, 0.0), (0.052, 0.052, 0.012)], 8, M_LEATHER_D, coll, close_top=False)
    orient(rim, top, d, Vector((1, 0, 0)))
    out = [case, rim]
    for k in range(5):
        a = k * 1.26
        p = top + Vector((math.cos(a) * 0.022, math.sin(a) * 0.022, 0.0))
        sh = L.tube("bolt_tail", [p - d * 0.02, p + d * 0.07], 0.005, 4, M_WOOD, coll)
        fl = L.box("bolt_fletch", (0.002, 0.024, 0.045), M_FLETCH, coll)
        orient(fl, p + d * 0.045, d, Vector((math.cos(a), math.sin(a), 0)))
        out += [sh, fl]
    for o in out:
        L.weight_all(o, "pelvis")
    return out


XBOW_INFO = {}


def kit_xbow(coll):
    """弩（左手握前托，拳洞穿过弩身）：弩臂（钢）、脚镫、弩机（牙）、扳机、弦（中点挂 bowstring 骨，上弦 / 射击时动画拉它）、槽里一支弩矢。
    弦静止 = 放开的样子（直的）；上好弦时弦在弩牙上。"""
    c, ax, n = fist_frame("l")
    f = ax
    u = n
    s = f.cross(u).normalized()
    out = []
    stock = L.tube("xb_stock", [c - f * 0.46 - u * 0.03, c - f * 0.3 - u * 0.012, c - f * 0.1, c + f * 0.1, c + f * 0.27],
                   [0.036, 0.03, 0.023, 0.021, 0.019], 6, WMAT["DarkWood"], coll)
    out.append(stock)
    pts = []
    rr = []
    for k in range(7):
        t = -1 + 2 * k / 6
        pts.append(c + f * (0.22 - 0.055 * t * t) + u * 0.012 + s * 0.34 * t)
        rr.append(0.016 - 0.006 * abs(t))
    prod = L.tube("xb_prod", pts, rr, 8, M_STEEL_D, coll)
    out.append(prod)
    bind = L.box("xb_bind", (0.05, 0.05, 0.06), M_LEATHER_D, coll)
    orient(bind, c + f * 0.22 + u * 0.01, f, s)
    out.append(bind)
    st = [c + f * 0.25 + s * 0.055, c + f * 0.33 + s * 0.065, c + f * 0.385 + s * 0.035, c + f * 0.4, c + f * 0.385 - s * 0.035, c + f * 0.33 - s * 0.065, c + f * 0.25 - s * 0.055]
    stirrup = L.tube("xb_stirrup", [p - u * 0.004 for p in st], 0.0065, 6, M_STEEL_D, coll, caps=False)
    out.append(stirrup)
    nut_at = c - f * 0.10 + u * 0.024
    nut = L.lathe("xb_nut", [(0.016, 0.016, -0.016), (0.017, 0.017, 0.0), (0.016, 0.016, 0.016)], 10, WMAT["Gold"], coll)
    orient(nut, nut_at, s, f)
    out.append(nut)
    trig = L.tube("xb_trigger", [c - f * 0.14 - u * 0.028, c - f * 0.27 - u * 0.05, c - f * 0.37 - u * 0.055], 0.006, 4, M_STEEL_D, coll)
    out.append(trig)
    # 槽里的弩矢（一直在）
    b0, b1 = c - f * 0.085 + u * 0.03, c + f * 0.235 + u * 0.03
    bolt = L.tube("xb_bolt", [b0, b1], 0.0055, 5, M_WOOD, coll)
    bh = L.lathe("xb_bolthead", [(0.008, 0.008, 0.0), (0.0, 0.0, 0.045)], 4, M_STEEL, coll)
    orient(bh, b1, f, s)
    bf = L.box("xb_boltfl", (0.002, 0.016, 0.05), M_FLETCH, coll)
    orient(bf, b0 + f * 0.03 + u * 0.01, f, s)
    out += [bolt, bh, bf]
    for o in out:
        L.weight_all(o, "hand_l")
    tl, tr = pts[0], pts[-1]
    mid = (tl + tr) * 0.5
    sgeo = L.tube("xb_string", [tl, tl.lerp(mid, 0.5), mid, mid.lerp(tr, 0.5), tr], 0.0024, 4, M_STRING, coll)
    vh = sgeo.vertex_groups.new(name="hand_l")
    vb = sgeo.vertex_groups.new(name="bowstring")
    span = (tr - tl).length
    for v in sgeo.data.vertices:
        d = abs((v.co - mid).dot((tr - tl).normalized())) / (span * 0.5)
        wb = max(0.0, 1.0 - d)
        vb.add([v.index], wb, "REPLACE")
        vh.add([v.index], 1.0 - wb, "REPLACE")
    out.append(sgeo)
    XBOW_INFO.update(mid=mid, nut=nut_at, fist=c, f=f, u=u, s=s, tip_l=tl, tip_r=tr)
    return out


# ---------------------------------------------------------------- 组装每个兵种
K.pose_grip(RIG)    # 先握拳：兵器按握拳后的拳心摆
bpy.context.view_layer.update()
PIECES = {}   # 兵种 → [(物体, 层)]；层：0 身体 / 1 头发、衣服 / 2 锁甲 / 3 罩袍、头盔 / 9 兵器（不遮别人）
for vn, spec in VARIANTS.items():
    coll = bpy.data.collections.new(vn)
    bpy.context.scene.collection.children.link(coll)
    pcs = []
    body = L.dup(BODY, vn + "_body", coll)
    body.data.materials[0] = SKIN[spec["skin"]]
    body.hide_render = False
    pcs.append((body, 0))
    if spec.get("helm") != "great" and spec.get("helm") != "great_crown":
        eyes = L.dup(EYES, vn + "_eyes", coll)
        eyes.hide_render = False
        pcs.append((eyes, 0))
    for h in spec.get("hair", []):
        for o in src("hair", h):
            o2 = L.dup(o, vn + "_" + o.name, coll)
            o2.hide_render = False
            o2.data.materials[0] = tint_mat(o.data.materials[0], spec.get("hairtint", (0.3, 0.2, 0.15)), vn + "_hair_" + h)
            pcs.append((o2, 1))
    outfit = []
    for o in src("outfit", spec["outfit"]):
        part = o.name.split(spec["outfit"] + "_")[-1].split(".")[0]
        if part in spec["parts"]:
            o2 = L.dup(o, vn + "_" + part, coll)
            o2.hide_render = False
            if part == "Head_Hood" and spec.get("hood") == "team":
                o2.data.materials[0] = M_TEAM
            pcs.append((o2, 1))
            outfit.append(o2)
    legs = [o for o in outfit if o.name.endswith("_Legs")]
    hose = None
    if spec.get("hose"):
        hose = make_hose(vn + "_hose", spec["hose"], coll)
        pcs.append((hose, 0.5))
    if spec.get("tunic"):
        pcs.append((make_tunic(vn + "_tunic", spec["tunic"], coll), 0.8))
    if spec.get("tunic_team"):
        pcs.append((make_tunic(vn + "_tunic", None, coll, mat=M_TUNIC_TEAM), 0.8))
    gamb = None
    if spec.get("gambeson") or spec.get("gambeson_team"):
        gamb = make_gambeson(vn + "_gambeson", spec.get("gambeson"), legs, coll, mat=M_QUILT_TEAM if spec.get("gambeson_team") else None)
        pcs.append((gamb, 1.2))
    armor = spec.get("armor", [])
    mail = None
    if "mail" in armor:
        mail = make_mail(vn + "_mail", [o for o in outfit], coll=coll)
        pcs.append((mail, 2))
    chs = None
    if "chausses" in armor:
        chs = make_chausses(vn + "_chausses", coll)
        pcs.append((chs, 2))
    if not spec.get("noshoes"):
        pcs.append((make_shoes(vn + "_shoes", [x for x in (hose, chs) if x], coll), 2.5))
    if "plates" in armor or "plates_arms" in armor:
        for o in make_plates(vn + "_pl", "plates" in armor, [x for x in (mail, chs, hose) if x], coll):
            pcs.append((o, 2.6))
    if "brigandine" in armor:
        pcs.append((make_brigandine(vn + "_brig", [x for x in (mail, gamb) if x] or outfit, coll), 3))
    if "tabard" in armor:
        pcs.append((make_surcoat_top(vn + "_tabard", gamb or mail, coll), 3))
    if "surcoat" in armor:
        top = make_surcoat_top(vn + "_surcoat", mail, coll)
        sk = make_skirt(vn + "_skirt", [mail, top] + [o for o in outfit if "Legs" in o.name], coll=coll)
        pcs += [(top, 3), (sk, 3)]
        for b in make_belt(vn + "_belt", 0.995, [top, sk], coll):
            pcs.append((b, 4))
    if "cape" in armor:
        pcs.append((make_cape(vn + "_cape", coll), 9))
    hk = spec.get("helm")
    hs = []
    if hk == "kettle":
        hs = helm_kettle(vn + "_kettle", coll)
    elif hk == "nasal":
        hs = helm_nasal(vn + "_nasal", coll)
    elif hk == "great":
        hs = helm_great(vn + "_great", False, coll)
    elif hk == "great_crown":
        hs = helm_great(vn + "_great", True, coll)
    elif hk == "cap":
        hs = helm_cap(vn, coll)
    elif hk == "bascinet":
        hs = helm_bascinet(vn + "_basc", coll)
    elif hk == "coif_nasal":
        hs = helm_coif(vn, coll) + helm_nasal_plain(vn + "_nasal", coll)
    elif hk == "great_crest":
        hs = helm_great(vn + "_great", False, coll) + crest(vn, coll)
    # 护鼻、帽檐不算「盖住」（射线会从鼻子、额头打到它们，把脸删出洞）；锁甲头巾在头盔里面一层；盔饰不遮别人
    def helm_layer(o):
        nm = o.name
        if nm.endswith("_bar") or nm.endswith("_brim") or "_crest" in nm:
            return 9
        if nm.endswith("_coif"):
            return 2.2
        return 3
    pcs += [(o, helm_layer(o)) for o in hs]
    for k in spec.get("kit", []):
        got = []
        if k == "sword":
            got = kit_sword(coll)
        elif k == "spear":
            got = kit_spear(coll)
        elif k == "lance":
            got = kit_lance(coll)
        elif k in ("heater", "round"):
            got = kit_shield(coll, k)
        elif k == "scabbard":
            got = kit_scabbard(coll)
        elif k == "bow":
            got = kit_bow(coll)
        elif k == "quiver":
            got = kit_quiver(coll)
        elif k == "dagger":
            got = kit_dagger(coll)
        elif k == "pike":
            got = kit_pike(coll)
        elif k == "halberd":
            got = kit_halberd(coll)
        elif k == "daneaxe":
            got = kit_daneaxe(coll)
        elif k == "gsword":
            got = kit_gsword(coll)
        elif k == "hammer":
            got = kit_hammer(coll)
        elif k == "xbow":
            got = kit_xbow(coll)
        elif k == "boltcase":
            got = kit_boltcase(coll)
        elif k == "pavise":
            got = kit_pavise(coll)
        elif k == "javelins":
            got = kit_javelins(coll)
        elif k == "buckler":
            got = kit_shield(coll, "round", scale=0.24)
        elif k == "backshield":
            got = kit_backshield(coll)
        pcs += [(o, 9) for o in got]
    for o, _ in pcs:
        if o.type == "MESH":
            L.bind(o, RIG)
            if o.users_collection and o.users_collection[0] != coll:
                for c in list(o.users_collection):
                    c.objects.unlink(o)
                coll.objects.link(o)
    PIECES[vn] = pcs
    print(vn, "pieces", len(pcs), "tris", sum(L.tris(o) for o, _ in pcs))


# ---------------------------------------------------------------- 握拳烤进网格、藏起来的面删掉
HAND = {}
for sd in ("l", "r"):
    c, ax, n = fist_frame(sd)
    HAND[sd] = {"wrist": list(L.bone_head(RIG, "hand_" + sd)), "fist": list(c), "axis": list(ax), "palm": list(n),
                "dir": list((L.bone_head(RIG, "hand_" + sd) - L.bone_head(RIG, "lowerarm_" + sd)).normalized())}
allm = [o for pcs in PIECES.values() for o, _ in pcs]
K.apply_pose_to_meshes(RIG, allm)


def cull(o, covers, maxd=0.12, push=False):
    """被外层盖住的面删掉（顶点沿法线往外打射线，碰到外层就算盖住；一个面的顶点全盖住才删）。"""
    bvh = L.bvh_of(covers)
    if bvh is None:
        return 0
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bm.normal_update()
    mw = o.matrix_world
    nm = mw.to_3x3()
    hid = {}
    near = {}
    for v in bm.verts:
        co = mw @ v.co
        n = (nm @ v.normal).normalized()
        h = bvh.ray_cast(co + n * 0.002, n, maxd)
        f = bvh.find_nearest(co, 0.03)
        d = f[3] if f[0] is not None else 1.0
        near[v.index] = d
        # 外层就贴在表面上（身体比衣服原本配的身材壮，大腿、胳膊会从紧身衣服里顶出来）也算盖住
        hid[v.index] = h[0] is not None or d < 0.012
    if push:
        # 没删的、离外层不到 2.5 厘米的顶点往里收 1.2 厘米（动起来不从衣服边上露出来）
        for v in bm.verts:
            if not hid[v.index] and near[v.index] < 0.025:
                v.co = v.co - v.normal * 0.012
    kill_f = [f for f in bm.faces if all(hid[v.index] for v in f.verts)]
    bmesh.ops.delete(bm, geom=kill_f, context="FACES")
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.to_mesh(o.data)
    bm.free()
    return len(kill_f)


for vn, pcs in PIECES.items():
    for o, lay in pcs:
        if lay >= 4 or o.name.endswith("_eyes"):
            continue
        covers = [p for p, l in pcs if lay < l < 9 and p is not o]
        if covers:
            n = cull(o, covers, push=o.name.endswith("_body"))
    keep = []
    for o, lay in pcs:
        if len(o.data.polygons) == 0:
            bpy.data.objects.remove(o, do_unlink=True)
        else:
            keep.append((o, lay))
    PIECES[vn] = keep
    print(vn, "after cull tris", sum(L.tris(o) for o, _ in keep))

# ---------------------------------------------------------------- 精简骨架
for vn, pcs in PIECES.items():
    for o, _ in pcs:
        K.merge_weights(RIG, o)
hl = L.bone_head(RIG, "hand_l")
mid = BOW_INFO.get("mid", hl + Vector((-0.12, 0, 0)))
anock = BOW_INFO.get("arrow_nock", L.bone_head(RIG, "spine_03") + Vector((-0.08, 0.22, 0.15)))
adir = BOW_INFO.get("arrow_dir", Vector((0, 0, -1)))
K.reduce_rig(RIG, {"bowstring": (mid, mid + BOW_INFO.get("out", Vector((1, 0, 0))) * 0.06), "arrow": (anock, anock + adir * 0.12)})
json.dump({"bow": {k: list(v) for k, v in BOW_INFO.items()}, "xbow": {k: list(v) for k, v in XBOW_INFO.items()}, "hand": HAND},
          open(os.path.join(OUT, "men_info.json"), "w"), indent=1)



# ---------------------------------------------------------------- 减面、合并、UV 图集、烘焙、导出
DEC = {0: 0.55, 1: 0.45, 2: 0.4, 3: 0.8, 4: 1.0, 9: 0.45}
# 按块名定减面比例（越细碎、越不显眼的减得越狠）；没列的按层
DEC_NAME = [("_eyes", 0.35), ("Arms_Bracer", 0.1), ("Feet_Boots", 0.14), ("Feet_KneePads", 0.3), ("Acc_Pauldron", 0.3), ("Body_Belts", 0.35),
            ("_Feet", 0.26), ("_Arms", 0.28), ("_Body", 0.36), ("_Legs", 0.45), ("Head_Hood", 0.35), ("_mail", 0.32), ("_chausses", 0.35),
            ("_surcoat", 0.5), ("_skirt", 1.0), ("_cape", 1.0), ("Hair_Beard", 0.4), ("Hair_", 0.4), ("Eyebrows", 0.3),
            ("_hose", 0.4), ("_shoes", 0.5), ("_gambeson", 0.4), ("_tunic", 0.45), ("spear", 0.3), ("shield", 0.3), ("sword", 0.4), ("bow", 0.5), ("Arrow", 0.35), ("dagger", 0.35), ("_body", 0.45),
            ("_brig", 0.5), ("_tabard", 0.5), ("_pl_vamb", 0.45), ("_pl_rere", 0.45), ("_pl_greave", 0.45), ("_pl_cuisse", 0.45), ("_coif", 0.4)]


def ratio_for(o, lay):
    for k, r in DEC_NAME:
        if k in o.name:
            return r
    return DEC.get(lay, 0.6)


from bakekit import decimate, join, ensure_uv, pin_uvmap, bake_variant, compose, final_material, atlas_uv


EXPORTED = {}
os.makedirs(OUT, exist_ok=True)
texdir = os.path.join(OUT, "_tex")
os.makedirs(texdir, exist_ok=True)
for vn, pcs in PIECES.items():
    for o, lay in pcs:
        t0 = L.tris(o)
        decimate(o, ratio_for(o, lay))
        print("  ", o.name, t0, "->", L.tris(o))
        ensure_uv(o)
        for m in o.data.materials:
            if m and m.use_nodes:
                pin_uvmap(m)
    objs = [o for o, _ in pcs]
    o = join(objs, "K_" + vn)
    # 去重顶点（弦和箭这些细件除外都已闭合）
    print(vn, "joined tris", L.tris(o), "verts", len(o.data.vertices), "mats", len(o.data.materials))
    if NOBAKE:
        EXPORTED[vn] = o
        continue
    atlas_uv(o)
    imgs = bake_variant(o, vn, TEX)
    files = compose(vn, imgs, texdir, TEX)
    fm = final_material(vn, files)
    o.data.materials.clear()
    o.data.materials.append(fm)
    me = o.data
    # 只留图集 UV
    me.uv_layers.remove(me.uv_layers["UVMap"])
    me.uv_layers["atlas"].name = "UVMap"
    EXPORTED[vn] = o

# 导出：每个兵种一个 glb（骨架 + 一块网格），不带动作
for b in RIG.data.bones:
    b.use_deform = True
for vn, o in EXPORTED.items():
    for x in bpy.context.selected_objects:
        x.select_set(False)
    RIG.select_set(True)
    o.select_set(True)
    bpy.context.view_layer.objects.active = RIG
    path = os.path.join(OUT, vn + ".glb")
    o.data.validate(clean_customdata=False)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_animations=False, export_skins=True,
                              export_all_influences=False, export_yup=True, export_apply=False, export_texcoords=True, export_normals=True,
                              export_materials="EXPORT", export_image_format="AUTO", export_def_bones=False, export_rest_position_armature=True)
    print("exported", path, os.path.getsize(path), "tris", L.tris(o))

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, "_men.blend"))
print("DONE")
