# 「铁冠」战马：Quaternius Farm Animals 的马（CC0）——缩到真马大小（马背高 1.5 米）、细分一级磨圆、配马衣（国色）+ 护颈布 + 钢面甲，
#   烘一张图，导出 models/med/horse.glb（骨架 HorseRig + 网格 H_horse）；动作（站、慢走、走、跑、跳、倒）导出另一个 glb 给 anim2lua.py。
#   blender -b --disable-autoexec --python tools/med/horse.py -- <素材根目录> <输出目录> [--preview 目录] [--variant war|light|heavy]
# 三种（第八十九包起）：war 战马（枣红、国色马衣到膝、钢面甲）→ horse.glb / H_horse；
#   light 轻骑的马（深栗色、只有鞍和一块国色小鞍褥、没有面甲）→ horse_light.glb / H_horse_light；
#   heavy 重甲马（灰马、马衣垂到小腿 + 锁甲护颈 + 钢面甲 + 胸甲）→ horse_heavy.glb / H_horse_heavy
# 马背上加了一根 seat 骨（骑手的座位）：动作导出时跟着马背一起颠，游戏里骑手的胯就放在它上面。
import bpy, bmesh, sys, os, math, json
from mathutils import Vector, Matrix, Quaternion
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import medlib as L
from bakekit import decimate, join, ensure_uv, pin_uvmap, bake_variant, compose, final_material, atlas_uv

A = L.ARGV
X, OUT = A[0], A[1]
PREVIEW = A[A.index("--preview") + 1] if "--preview" in A else None
VAR = A[A.index("--variant") + 1] if "--variant" in A else "war"
SUF = "" if VAR == "war" else "_" + VAR
P = L.paths(X)
L.reset()
SC = bpy.context.scene
SC.render.fps = 24
objs = L.imp(P["horse"])
RIG = [o for o in objs if o.type == "ARMATURE"][0]
HM = [o for o in objs if o.type == "MESH"][0]
RIG.name = "HorseRig"
RIG.data.name = "HorseRig"
HM.name = "H_horse" + SUF

# ---------------------------------------------------------------- 缩放到真马大小（马背 4.9 → 1.50 米）
S = 1.50 / 4.9
for o in (RIG,):
    o.scale = (S, S, S)
bpy.context.view_layer.update()
for o in bpy.context.selected_objects:
    o.select_set(False)
RIG.select_set(True)
HM.select_set(True)
bpy.context.view_layer.objects.active = RIG
with bpy.context.temp_override(active_object=RIG, selected_objects=[RIG, HM], selected_editable_objects=[RIG, HM]):
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
# 动作里的骨头位移也按比例缩（应用缩放只改骨架，不改动作）
for a in bpy.data.actions:
    for fc in a.fcurves:
        if fc.data_path.endswith(".location"):
            for kp in fc.keyframe_points:
                kp.co[1] *= S
                kp.handle_left[1] *= S
                kp.handle_right[1] *= S
mw = HM.matrix_world
pts = [mw @ v.co for v in HM.data.vertices]
print("horse size", max(p.z for p in pts), min(p.y for p in pts), max(p.y for p in pts))

# ---------------------------------------------------------------- 细分一级（低模的硬棱磨圆），平滑着色
m = HM.modifiers.new("sub", "SUBSURF")
m.levels = 1
m.render_levels = 1
bpy.context.view_layer.objects.active = HM
with bpy.context.temp_override(object=HM, active_object=HM):
    bpy.ops.object.modifier_move_to_index(modifier="sub", index=0)
L.apply_mod(HM, "sub")
for p in HM.data.polygons:
    p.use_smooth = True
if HM.data.uv_layers:
    pass
else:
    HM.data.uv_layers.new(name="UVMap")

# 毛色：枣红（腿下半截、口鼻发黑），鬃毛 / 尾巴 / 蹄子用原来的深色材质
coat = L.mat_plain("coat", (0.36, 0.2, 0.11), 0.0, 0.55)
nt, p = L._bsdf(coat)
tc = nt.nodes.new("ShaderNodeTexCoord")
sep = nt.nodes.new("ShaderNodeSeparateXYZ")
nt.links.new(tc.outputs["Object"], sep.inputs[0])
mr = nt.nodes.new("ShaderNodeMapRange")
mr.inputs["From Min"].default_value = 0.30
mr.inputs["From Max"].default_value = 0.55
nt.links.new(sep.outputs[2], mr.inputs["Value"])
nz = L._noise(nt, 14.0, 5.0)
ramp = nt.nodes.new("ShaderNodeValToRGB")
ramp.color_ramp.elements[0].color = (0.035, 0.022, 0.016, 1)
COAT = {"war": (0.40, 0.22, 0.12), "light": (0.25, 0.14, 0.08), "heavy": (0.56, 0.55, 0.53)}[VAR]
ramp.color_ramp.elements[1].color = tuple(L.lin(COAT)) + (1,)
if VAR == "heavy":
    ramp.color_ramp.elements[0].color = (0.16, 0.16, 0.16, 1)   # 灰马：腿下半截深灰
mul = nt.nodes.new("ShaderNodeMath")
mul.operation = "MULTIPLY"
nt.links.new(mr.outputs["Result"], mul.inputs[0])
mr2 = nt.nodes.new("ShaderNodeMapRange")
mr2.inputs["To Min"].default_value = 0.85
mr2.inputs["To Max"].default_value = 1.0
nt.links.new(nz.outputs["Fac"], mr2.inputs["Value"])
nt.links.new(mr2.outputs["Result"], mul.inputs[1])
nt.links.new(mul.outputs[0], ramp.inputs["Fac"])
nt.links.new(ramp.outputs["Color"], p.inputs["Base Color"])
dark = L.mat_plain("mane", (0.05, 0.04, 0.035), 0.0, 0.7)
for i, mt in enumerate(HM.data.materials):
    HM.data.materials[i] = coat if i == 0 else dark

# ---------------------------------------------------------------- 马衣（国色）：沿马身一圈圈量宽度、垂到膝盖
M_TEAM = L.mat_cloth("h_team", (0.6, 0.1, 0.1), team=0.12, fold=0.4)
nt, p = L._bsdf(M_TEAM)
for l in list(p.inputs["Base Color"].links):
    nt.links.remove(l)
p.inputs["Base Color"].default_value = (0, 0, 0, 1)
M_TEAM["alpha_lo"], M_TEAM["alpha_hi"] = 0.1, 0.45
M_TRIM = L.mat_cloth("h_trim", (0.55, 0.42, 0.16), fold=0.2)
M_STEEL = L.mat_metal("h_steel", (0.62, 0.63, 0.64), 0.38, 0.4)
M_LEATHER = L.mat_leather("h_leather", (0.22, 0.13, 0.07))

body_pts = [p for p in pts]
HEM = {"war": 0.62, "light": 0.62, "heavy": 0.44}[VAR]


def section(y, band=0.12):
    sl = [p for p in body_pts if abs(p.y - y) < band and p.z > 0.78]
    if not sl:
        return None
    return max(p.z for p in sl), max(abs(p.x) for p in sl), min(p.z for p in sl)


ys = [-0.52 + (0.80 + 0.52) * k / 13 for k in range(14)]
rows = []
for y in ys:
    s = section(y)
    if s is None:
        continue
    ztop, xw, zlow = s
    rows.append((y, ztop + 0.05, xw + 0.06))
# 马身是低模，一段段量出来高低不齐：顶线用二次曲线拟合，宽度取最大值往两头收（布是一整块往下垂的，不跟着坑洼走）
import numpy as np
yy = np.array([r[0] for r in rows])
zz = np.array([r[1] for r in rows])
ww = np.array([r[2] for r in rows])
cz = np.polyfit(yy, zz, 2)
wmax = float(np.percentile(ww, 80))
yc = (yy[0] + yy[-1]) / 2
half = (yy[-1] - yy[0]) / 2
rows = [(float(y), float(np.polyval(cz, y)), wmax * (1 - 0.18 * ((y - yc) / half) ** 4)) for y in yy]
bm = bmesh.new()
grid = []
NA = 15
for (y, ztop, w) in rows:
    zs = ztop - w * 0.9   # 弧到这儿转成竖直往下垂
    ring = []
    for k in range(NA):
        t = k / (NA - 1)            # 0 左边下摆 → 1 右边下摆
        if t < 0.25:                # 左边竖直那段
            u = t / 0.25
            ring.append(Vector((w, y, HEM + (zs - HEM) * u)))
        elif t > 0.75:
            u = (t - 0.75) / 0.25
            ring.append(Vector((-w, y, zs + (HEM - zs) * u)))
        else:
            a = (t - 0.25) / 0.5 * math.pi   # 0 → π：从左边经马背到右边
            ring.append(Vector((w * math.cos(a), y, zs + (ztop - zs) * math.sin(a))))
    grid.append([bm.verts.new(v) for v in ring])
uvl = bm.loops.layers.uv.new("UVMap")
for r in range(len(grid) - 1):
    for k in range(NA - 1):
        f = bm.faces.new((grid[r][k], grid[r][k + 1], grid[r + 1][k + 1], grid[r + 1][k]))
        hem = (k == 0 or k == NA - 2)
        f.material_index = 1 if hem else 0
        for lp, (a, b) in zip(f.loops, ((k, r), (k + 1, r), (k + 1, r + 1), (k, r + 1))):
            lp[uvl].uv = (a / (NA - 1), b / (len(grid) - 1))
# 胸前一片（挡在两条前腿前面，往前鼓）
y0, zt0, w0 = rows[0]
chest = []
CN = 9
for r in range(5):
    z = (zt0 - 0.25) + (HEM - (zt0 - 0.25)) * r / 4
    row = []
    for k in range(CN):
        x = w0 * (k / (CN - 1) * 2 - 1)
        y = y0 - 0.02 - 0.08 * (1 - (x / w0) ** 2) - 0.02 * r
        row.append(bm.verts.new((x, y, z)))
    chest.append(row)
for r in range(4):
    for k in range(CN - 1):
        f = bm.faces.new((chest[r][k + 1], chest[r][k], chest[r + 1][k], chest[r + 1][k + 1]))
        f.material_index = 1 if r == 3 else 0
        for lp, (a, b) in zip(f.loops, ((k + 1, r), (k, r), (k, r + 1), (k + 1, r + 1))):
            lp[uvl].uv = (a / (CN - 1), b / 4)
me = bpy.data.meshes.new("caparison")
bm.to_mesh(me)
bm.free()
if VAR == "light":
    # 轻马：不要马衣，换一块小鞍褥（马背中段、垂到肚子上沿）
    bm = bmesh.new()
    sub = [r for r in rows if -0.2 <= r[0] <= 0.46]
    grid = []
    for (y, ztop, w) in sub:
        zs = ztop - w * 0.9
        hem = max(zs - 0.18, 0.98)
        ring = []
        for k in range(NA):
            t = k / (NA - 1)
            if t < 0.25:
                u = t / 0.25
                ring.append(Vector((w, y, hem + (zs - hem) * u)))
            elif t > 0.75:
                u = (t - 0.75) / 0.25
                ring.append(Vector((-w, y, zs + (hem - zs) * u)))
            else:
                a = (t - 0.25) / 0.5 * math.pi
                ring.append(Vector((w * math.cos(a), y, zs + (ztop - zs) * math.sin(a))))
        grid.append([bm.verts.new(v) for v in ring])
    uvl = bm.loops.layers.uv.new("UVMap")
    for r in range(len(grid) - 1):
        for k in range(NA - 1):
            f = bm.faces.new((grid[r][k], grid[r][k + 1], grid[r + 1][k + 1], grid[r + 1][k]))
            f.material_index = 1 if (k == 0 or k == NA - 2 or r == 0 or r == len(grid) - 2) else 0
            for lp, (a, b) in zip(f.loops, ((k, r), (k + 1, r), (k + 1, r + 1), (k, r + 1))):
                lp[uvl].uv = (a / (NA - 1), b / (len(grid) - 1))
    me = bpy.data.meshes.new("caparison")
    bm.to_mesh(me)
    bm.free()
me.materials.append(M_TEAM)
me.materials.append(M_TRIM)
for pg in me.polygons:
    pg.use_smooth = True
CAP = L.link(bpy.data.objects.new("caparison", me))
L.solidify(CAP, 0.008)

# 权重：上面跟马身（按前后：Shoulders / Body / Hips），下摆一半跟最近的大腿骨（腿摆起来布跟着动）
vg = {}
for n in ("Shoulders", "Body", "Hips", "FrontUpLeg.L", "FrontUpLeg.R", "BackUpLeg.L", "BackUpLeg.R"):
    vg[n] = CAP.vertex_groups.new(name=n)
yf, yb = rows[0][0], rows[-1][0]
for v in CAP.data.vertices:
    c = v.co
    t = (c.y - yf) / (yb - yf)
    top = {}
    if t < 0.35:
        top = {"Shoulders": 1 - t / 0.35 * 0.5, "Body": t / 0.35 * 0.5}
    elif t < 0.65:
        top = {"Body": 1.0}
    else:
        u = (t - 0.65) / 0.35
        top = {"Body": 1 - u * 0.7, "Hips": u * 0.7}
    low = min(1.0, max(0.0, (1.05 - c.z) / (1.05 - HEM)))   # 越往下越跟腿
    legw = 0.55 * low
    side = "L" if c.x > 0 else "R"
    leg = ("FrontUpLeg." if t < 0.5 else "BackUpLeg.") + side
    for n, w in top.items():
        vg[n].add([v.index], w * (1 - legw), "REPLACE")
    if legw > 0.01:
        vg[leg].add([v.index], legw, "REPLACE")

# 护颈布（脖子一圈国色）、钢面甲（脸前面）：从马身网格挑面往外推
def hm_groups_dominant():
    names = {g.index: g.name for g in HM.vertex_groups}
    out = []
    for v in HM.data.vertices:
        best, bw = None, -1
        for g in v.groups:
            if g.weight > bw:
                best, bw = names.get(g.group), g.weight
        out.append(best)
    return out


DOM = hm_groups_dominant()


def keep_neck(f, cos):
    return all(DOM[v.index] in ("Neck", "Shoulders") for v in f.verts) and all(c.z > 1.05 for c in cos)


def keep_face(f, cos):
    return all(DOM[v.index] == "Head" for v in f.verts) and all(c.z > 1.45 for c in cos)


FACE = None
if VAR != "light":
    FACE = L.shell(HM, "chanfron", keep_face, lambda co, n: 0.018, M_STEEL, smooth=2)
    L.solidify(FACE, 0.006)
EXTRA = []
if VAR == "heavy":
    M_MAIL = L.mat_mail("h_mail")
    CRINET = L.shell(HM, "crinet", lambda f, cos: keep_neck(f, cos) and all(c.z > 1.12 for c in cos), lambda co, n: 0.022, M_MAIL, smooth=3)
    L.solidify(CRINET, 0.005)
    EXTRA.append(CRINET)

# 马鞍（骑手座下，高鞍桥）
SEAT = None
s_mid = section(0.12)
if s_mid:
    zt = s_mid[0]
    saddle = L.lathe("saddle", [(0.20, 0.30, zt - 0.02), (0.22, 0.31, zt + 0.03), (0.18, 0.27, zt + 0.06), (0.0, 0.0, zt + 0.065)], 16, M_LEATHER)
    saddle.location = (0, 0.12, 0)
    L.apply_tf(saddle)
    cantle = pommel = None
    for o in (saddle,):
        w = o.vertex_groups.new(name="Body")
        w.add(range(len(o.data.vertices)), 1.0, "REPLACE")
    SEAT = Vector((0, 0.12, zt + 0.065))
else:
    saddle = cantle = pommel = None

# ---------------------------------------------------------------- seat 骨（骑手座位，挂在 Body 下）
bpy.context.view_layer.objects.active = RIG
for o in bpy.context.selected_objects:
    o.select_set(False)
RIG.select_set(True)
bpy.ops.object.mode_set(mode="EDIT")
eb = RIG.data.edit_bones
sb = eb.new("seat")
sb.head = SEAT
sb.tail = SEAT + Vector((0, -0.2, 0))      # 骨头朝马头方向
sb.parent = eb["Body"]
sb.use_deform = True
bpy.ops.object.mode_set(mode="OBJECT")

pieces = [HM, CAP] + [o for o in (FACE, saddle) if o] + EXTRA
for o in pieces:
    L.bind(o, RIG)

# ---------------------------------------------------------------- 合并、烘图、导出
for o in pieces:
    ensure_uv(o)
    for mt in o.data.materials:
        if mt and mt.use_nodes:
            pin_uvmap(mt)
H = join(pieces, "H_horse" + SUF)
print("horse tris", L.tris(H))
atlas_uv(H)
os.makedirs(OUT, exist_ok=True)
texdir = os.path.join(OUT, "_tex")
os.makedirs(texdir, exist_ok=True)
imgs = bake_variant(H, "horse" + SUF, 1024)
files = compose("horse" + SUF, imgs, texdir, 1024)
fm = final_material("horse" + SUF, files)
H.data.materials.clear()
H.data.materials.append(fm)
H.data.uv_layers.remove(H.data.uv_layers["UVMap"])
H.data.uv_layers["atlas"].name = "UVMap"
H.data.validate(clean_customdata=False)

# 动作改名
names = {"Idle": "h_idle", "WalkSlow": "h_walkslow", "Walk": "h_walk", "Run": "h_gallop", "Jump": "h_jump", "Death": "h_die"}
acts = {}
for a in list(bpy.data.actions):
    base = a.name.split("|")[-1]
    if base in names:
        a.name = names[base]
        a.use_fake_user = True
        acts[a.name] = a
    else:
        bpy.data.actions.remove(a)

if PREVIEW:
    os.makedirs(PREVIEW, exist_ok=True)
    nt = fm.node_tree
    p = nt.nodes.get("Principled BSDF")
    tex = [n for n in nt.nodes if n.type == "TEX_IMAGE" and n.image and n.image.name.endswith("_col.png")][0]
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    nt.links.new(tex.outputs["Alpha"], mix.inputs["Factor"])
    mix.inputs[6].default_value = (0.08, 0.12, 0.45, 1)
    nt.links.new(tex.outputs["Color"], mix.inputs[7])
    nt.links.new(mix.outputs[2], p.inputs["Base Color"])
    RIG.animation_data_create()
    for an, fr in (("h_idle", 1), ("h_gallop", 1), ("h_gallop", 8), ("h_gallop", 15), ("h_walk", 20)):
        RIG.animation_data.action = acts[an]
        SC.frame_set(fr)
        L.render(os.path.join(PREVIEW, "horse%s_%s_%d.png" % (SUF, an, fr)), (0, 0.1, 1.0), dist=4.6, yaw=60, size=(420, 360), samples=10)
    nt.links.new(tex.outputs["Color"], p.inputs["Base Color"])
    RIG.animation_data.action = None

for b in RIG.data.bones:
    b.use_deform = True
for o in bpy.context.selected_objects:
    o.select_set(False)
RIG.select_set(True)
H.select_set(True)
bpy.context.view_layer.objects.active = RIG
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "horse%s.glb" % SUF), export_format="GLB", use_selection=True, export_animations=False, export_skins=True,
                          export_all_influences=False, export_yup=True, export_texcoords=True, export_normals=True, export_materials="EXPORT",
                          export_def_bones=False, export_rest_position_armature=True)
# 动作 glb（只要骨架）
bpy.data.objects.remove(H, do_unlink=True)
for o in list(bpy.data.objects):
    if o is not RIG:
        bpy.data.objects.remove(o, do_unlink=True)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, "horse_anim.glb"), export_format="GLB", export_animations=True, export_animation_mode="ACTIONS",
                          export_force_sampling=True, export_frame_step=1, export_skins=False, export_yup=True, export_def_bones=False,
                          export_rest_position_armature=True, export_optimize_animation_size=False, export_reset_pose_bones=True)
json.dump({"scale": S, "seat": list(SEAT) if SEAT else None, "clips": sorted(acts.keys())}, open(os.path.join(OUT, "horse_info.json"), "w"), indent=1)
print("HORSE DONE", VAR, os.path.getsize(os.path.join(OUT, "horse%s.glb" % SUF)))
