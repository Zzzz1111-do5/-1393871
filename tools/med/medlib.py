# 中世纪（铁冠）素材管线共用的 Blender 函数：导入、复制、骨骼权重、壳体（锁甲 / 罩袍从身体表面往外长）、旋转体（头盔）、
#   武器摆到拳心、手指握拳、渲染检查。被 tools/med/men.py（士兵）、horse.py（马）、anim.py（动作）调用。
# 素材全是 Quaternius 的 CC0（公有领域）：Universal Base Characters、Modular Character Outfits - Fantasy、Medieval Weapons Pack、
#   Universal Animation Library 1 / 2、Farm Animals、Medieval Village MegaKit、Stylized Nature MegaKit（免费档）。
import bpy, bmesh, math, os, sys
from mathutils import Vector, Matrix, Quaternion
from mathutils.bvhtree import BVHTree

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def paths(X):
    U = X + "/ubc/Universal Base Characters[Standard]"
    return {
        "body": U + "/Base Characters/Godot - UE/Superhero_Male_FullBody.gltf",
        "skin": U + "/Base Characters/Textures",
        "hair": U + "/Hairstyles/Rigged to Head Bone/glTF (Godot -Unreal)",
        "outfit": X + "/outfits/Modular Character Outfits - Fantasy[Standard]/Exports/glTF (Godot-Unreal)/Outfits",
        "wpn": X + "/weapons/FBX",
        "ual1": X + "/ual/Universal Animation Library[Standard]/Unreal-Godot/UAL1_Standard.glb",
        "ual2": X + "/ual2/Universal Animation Library 2[Standard]/Unreal-Godot/UAL2_Standard.glb",
        "ual1rm": X + "/ual/Universal Animation Library[Standard]/Unreal-Godot/UAL1_Standard_RM.glb",
        "horse": X + "/animals/FBX/Horse.fbx",
    }


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def imp(path):
    """导入一个文件，返回新加的物体；网格的形态键（脸部表情）清掉（士兵用不上，留着改不了修改器）；FBX 材质的透明度归 1（Quaternius 的 FBX 导进来 alpha = 0）。"""
    before = set(bpy.data.objects)
    if path.lower().endswith((".glb", ".gltf")):
        bpy.ops.import_scene.gltf(filepath=path)
    else:
        bpy.ops.import_scene.fbx(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    for o in new:
        if o.type == "MESH":
            if o.data.shape_keys:
                o.shape_key_clear()
            for m in o.data.materials:
                if m and m.use_nodes:
                    m.blend_method = "OPAQUE"
                    p = m.node_tree.nodes.get("Principled BSDF")
                    if p and not p.inputs["Alpha"].is_linked:
                        p.inputs["Alpha"].default_value = 1.0
    return new


def link(o, coll=None):
    (coll or bpy.context.scene.collection).objects.link(o)
    return o


def dup(o, name, coll=None):
    o2 = o.copy()
    o2.data = o.data.copy()
    o2.name = name
    o2.data.name = name
    o2.animation_data_clear()
    return link(o2, coll)


def bind(o, rig):
    """挂到骨架上（父子 + Armature 修改器），世界坐标不变。"""
    mw = o.matrix_world.copy()
    o.parent = rig
    o.matrix_world = mw
    mod = None
    for m in o.modifiers:
        if m.type == "ARMATURE":
            mod = m
    if not mod:
        mod = o.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    return o


def kill(objs):
    for o in list(objs):
        if o and o.name in bpy.data.objects:
            bpy.data.objects.remove(o, do_unlink=True)


def weight_all(o, bone, w=1.0):
    vg = o.vertex_groups.get(bone) or o.vertex_groups.new(name=bone)
    vg.add(range(len(o.data.vertices)), w, "REPLACE")


def tris(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def bone_head(rig, name):
    return rig.matrix_world @ rig.data.bones[name].head_local


def bone_tail(rig, name):
    return rig.matrix_world @ rig.data.bones[name].tail_local


def group_bounds(o, group, thr=0.5):
    """某块网格里某根骨头权重 ≥ thr 的顶点的包围盒（世界坐标）。"""
    vg = o.vertex_groups.get(group)
    if not vg:
        return None
    gi = vg.index
    mw = o.matrix_world
    pts = []
    for v in o.data.vertices:
        for g in v.groups:
            if g.group == gi and g.weight >= thr:
                pts.append(mw @ v.co)
                break
    if not pts:
        return None
    mn = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    mx = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return mn, mx


def bvh_of(objs):
    """几块网格（世界坐标、当前姿态 = 静止姿态）合成一棵 BVH。"""
    verts, polys = [], []
    dg = bpy.context.evaluated_depsgraph_get()
    for o in objs:
        ev = o.evaluated_get(dg)
        me = ev.to_mesh()
        mw = o.matrix_world
        base = len(verts)
        verts.extend(mw @ v.co for v in me.vertices)
        polys.extend([base + i for i in p.vertices] for p in me.polygons)
        ev.to_mesh_clear()
    return BVHTree.FromPolygons(verts, polys, all_triangles=False) if polys else None


def dominant(v, names):
    """顶点权重最大的那个组名（names = 组号 → 组名）。"""
    best, bw = None, -1
    for g in v.groups:
        if g.weight > bw:
            best, bw = names.get(g.group), g.weight
    return best


def shell(src, name, keep_face, offset, mat, coll=None, smooth=6, vfilter=None):
    """从 src（身体）挑一部分面复制出来、沿法线往外推 offset(v) 米，权重跟着身体——锁甲、罩袍上半身、帽子壳都这样长出来，跟身体一起动。
    keep_face(face, vco_list) → True 保留；offset(world_co, normal) → 米；推之前把推出距离在网格上抹匀几遍（不起疙瘩）。"""
    me = src.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.verts.ensure_lookup_table()
    mw = src.matrix_world
    kill_f = [f for f in bm.faces if not keep_face(f, [mw @ v.co for v in f.verts])]
    bmesh.ops.delete(bm, geom=kill_f, context="FACES")
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.normal_update()
    bm.verts.ensure_lookup_table()
    off = [offset(mw @ v.co, (mw.to_3x3() @ v.normal).normalized()) for v in bm.verts]
    for _ in range(smooth):
        new = []
        for v in bm.verts:
            ns = [e.other_vert(v).index for e in v.link_edges]
            new.append(0.5 * off[v.index] + 0.5 * (sum(off[i] for i in ns) / len(ns) if ns else off[v.index]))
        off = new
    for v in bm.verts:
        v.co = v.co + v.normal * off[v.index]
    me2 = bpy.data.meshes.new(name)
    bm.to_mesh(me2)
    bm.free()
    me2.materials.clear()
    me2.materials.append(mat)
    for p in me2.polygons:
        p.material_index = 0
        p.use_smooth = True
    o = bpy.data.objects.new(name, me2)
    o.matrix_world = mw.copy()
    for vg in src.vertex_groups:
        o.vertex_groups.new(name=vg.name)
    link(o, coll)
    return o


def lathe(name, prof, seg, mat, coll=None, close_top=True, arc=None):
    """旋转体：prof = [(半径x, 半径y, z), ...] 从下到上（椭圆截面），绕 z 轴转 seg 段；arc = (起角, 止角) 只要一段弧（开口头盔）。"""
    bm = bmesh.new()
    rings = []
    full = arc is None
    a0, a1 = (0.0, 2 * math.pi) if full else arc
    n = seg if full else seg + 1
    for (rx, ry, z) in prof:
        ring = []
        for i in range(n):
            a = a0 + (a1 - a0) * i / seg
            ring.append(bm.verts.new((rx * math.cos(a), ry * math.sin(a), z)))
        rings.append(ring)
    for r in range(len(rings) - 1):
        for i in range(seg):
            j = (i + 1) % n if full else i + 1
            bm.faces.new((rings[r][i], rings[r][j], rings[r + 1][j], rings[r + 1][i]))
    if close_top and full and prof[-1][0] > 1e-4:
        c = bm.verts.new((0, 0, prof[-1][2]))
        for i in range(seg):
            bm.faces.new((rings[-1][i], rings[-1][(i + 1) % n], c))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    for p in me.polygons:
        p.use_smooth = True
    o = bpy.data.objects.new(name, me)
    link(o, coll)
    return o


def box(name, size, mat, coll=None):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    o = bpy.data.objects.new(name, me)
    link(o, coll)
    return o


def tube(name, pts, radius, seg, mat, coll=None, caps=True):
    """沿折线 pts 的圆管（弓弦、矛杆、箭杆）。radius 可以是数或与 pts 等长的表。"""
    bm = bmesh.new()
    rings = []
    rr = radius if isinstance(radius, (list, tuple)) else [radius] * len(pts)
    for k, p in enumerate(pts):
        p = Vector(p)
        d = (Vector(pts[min(k + 1, len(pts) - 1)]) - Vector(pts[max(k - 1, 0)])).normalized()
        a = d.orthogonal().normalized()
        b = d.cross(a).normalized()
        ring = [bm.verts.new(p + (a * math.cos(2 * math.pi * i / seg) + b * math.sin(2 * math.pi * i / seg)) * rr[k]) for i in range(seg)]
        rings.append(ring)
    for k in range(len(rings) - 1):
        for i in range(seg):
            j = (i + 1) % seg
            bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
    if caps:
        bm.faces.new(list(reversed(rings[0])))
        bm.faces.new(rings[-1])
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    for p in me.polygons:
        p.use_smooth = True
    o = bpy.data.objects.new(name, me)
    link(o, coll)
    return o


def apply_tf(o):
    """把物体的变换烤进网格（之后 matrix_world = 单位）。"""
    me = o.data
    me.transform(o.matrix_world)
    o.matrix_world = Matrix.Identity(4)


def solidify(o, t):
    m = o.modifiers.new("sol", "SOLIDIFY")
    m.thickness = t
    m.offset = -1
    bpy.context.view_layer.objects.active = o
    with bpy.context.temp_override(object=o, active_object=o, selected_objects=[o]):
        bpy.ops.object.modifier_apply(modifier=m.name)


def apply_mod(o, name):
    with bpy.context.temp_override(object=o, active_object=o, selected_objects=[o], selected_editable_objects=[o]):
        bpy.ops.object.modifier_apply(modifier=name)


def frame_world(rig, bone):
    """骨头静止时的世界矩阵（Blender 骨头局部：y 沿骨头）。"""
    return rig.matrix_world @ rig.data.bones[bone].matrix_local


# ---------------------------------------------------------------- 材质（程序纹理，后面烘进一张图）
def lin(rgb):
    """写的颜色是屏幕上看到的（sRGB），Blender 材质要线性值。"""
    return tuple((c / 12.92) if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb[:3])


def _bsdf(m):
    m.use_nodes = True
    nt = m.node_tree
    p = nt.nodes.get("Principled BSDF")
    return nt, p


def mat_plain(name, rgb, metal=0.0, rough=0.6, team=1.0):
    """纯色材质。team < 1：这里是「国色」区（烘图时 alpha = team：Roblox 里按 MeshPart.Color 染色，越小越接近国色）。
    颜色按屏幕色（sRGB）写；金属（metal > 0.5）的颜色是反射率，照写。"""
    if metal < 0.5:
        rgb = lin(rgb)
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    nt, p = _bsdf(m)
    p.inputs["Base Color"].default_value = (rgb[0], rgb[1], rgb[2], 1)
    p.inputs["Metallic"].default_value = metal
    p.inputs["Roughness"].default_value = rough
    m["team"] = team
    m.diffuse_color = (rgb[0], rgb[1], rgb[2], 1)
    return m


def _noise(nt, scale, detail=6.0, coord="Object"):
    tc = nt.nodes.new("ShaderNodeTexCoord")
    nz = nt.nodes.new("ShaderNodeTexNoise")
    nz.inputs["Scale"].default_value = scale
    nz.inputs["Detail"].default_value = detail
    nt.links.new(tc.outputs[coord], nz.inputs["Vector"])
    return nz


def mat_metal(name, rgb, rough=0.42, wear=0.35):
    """钢（头盔、盾边、剑）：细划痕 + 斑驳的旧锈色。"""
    m = mat_plain(name, rgb, 1.0, rough)
    nt, p = _bsdf(m)
    nz = _noise(nt, 60.0, 8.0)
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (rgb[0] * (1 - wear), rgb[1] * (1 - wear * 1.1), rgb[2] * (1 - wear * 1.3), 1)
    ramp.color_ramp.elements[1].color = (rgb[0], rgb[1], rgb[2], 1)
    nt.links.new(nz.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], p.inputs["Base Color"])
    rr = nt.nodes.new("ShaderNodeMapRange")
    rr.inputs["To Min"].default_value = rough - 0.12
    rr.inputs["To Max"].default_value = rough + 0.15
    nt.links.new(nz.outputs["Fac"], rr.inputs["Value"])
    nt.links.new(rr.outputs["Result"], p.inputs["Roughness"])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.08
    nt.links.new(nz.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], p.inputs["Normal"])
    return m


def mat_mail(name, rgb=(0.36, 0.37, 0.38), ring=0.011):
    """锁子甲：一排排小环（Voronoi 距离做环，隔行错开），金属、偏暗，环缝里发黑。ring = 环的直径（米，略放大，远处才读得出是锁甲）。"""
    m = mat_plain(name, rgb, 1.0, 0.5)
    nt, p = _bsdf(m)
    tc = nt.nodes.new("ShaderNodeTexCoord")
    vor = nt.nodes.new("ShaderNodeTexVoronoi")
    vor.feature = "F1"
    vor.inputs["Scale"].default_value = 1.0 / ring
    vor.inputs["Randomness"].default_value = 0.0
    nt.links.new(tc.outputs["Object"], vor.inputs["Vector"])
    # 环 = 到格点的距离在 0.25～0.45 之间；环外（缝）发黑
    mr = nt.nodes.new("ShaderNodeMapRange")
    mr.interpolation_type = "SMOOTHSTEP"
    mr.inputs["From Min"].default_value = 0.18
    mr.inputs["From Max"].default_value = 0.34
    nt.links.new(vor.outputs["Distance"], mr.inputs["Value"])
    mr2 = nt.nodes.new("ShaderNodeMapRange")
    mr2.interpolation_type = "SMOOTHSTEP"
    mr2.inputs["From Min"].default_value = 0.48
    mr2.inputs["From Max"].default_value = 0.40
    nt.links.new(vor.outputs["Distance"], mr2.inputs["Value"])
    mul = nt.nodes.new("ShaderNodeMath")
    mul.operation = "MULTIPLY"
    nt.links.new(mr.outputs["Result"], mul.inputs[0])
    nt.links.new(mr2.outputs["Result"], mul.inputs[1])
    nz = _noise(nt, 18.0, 4.0)
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (0.05, 0.05, 0.05, 1)
    ramp.color_ramp.elements[1].color = (rgb[0], rgb[1], rgb[2], 1)
    mix = nt.nodes.new("ShaderNodeMath")
    mix.operation = "MULTIPLY"
    nt.links.new(mul.outputs["Value"], mix.inputs[0])
    sc = nt.nodes.new("ShaderNodeMapRange")
    sc.inputs["To Min"].default_value = 0.75
    sc.inputs["To Max"].default_value = 1.0
    nt.links.new(nz.outputs["Fac"], sc.inputs["Value"])
    nt.links.new(sc.outputs["Result"], mix.inputs[1])
    nt.links.new(mix.outputs["Value"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], p.inputs["Base Color"])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.45
    bump.inputs["Distance"].default_value = 0.004
    nt.links.new(mul.outputs["Value"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], p.inputs["Normal"])
    return m


def mat_cloth(name, rgb, team=1.0, fold=0.35, weave=260.0, coord="Object"):
    """布（罩袍、兜帽、衬帽）：织纹 + 大褶子明暗。team < 1 是国色布：底色黑、alpha = 褶子压暗的程度（Roblox 里 = 国色 ×(1 − alpha)）。"""
    m = mat_plain(name, rgb, 0.0, 0.85, team)
    rgb = lin(rgb)
    nt, p = _bsdf(m)
    big = _noise(nt, 7.0, 3.0, coord)
    fine = _noise(nt, weave, 2.0, coord)
    mixn = nt.nodes.new("ShaderNodeMix")
    mixn.data_type = "FLOAT"
    mixn.inputs["Factor"].default_value = 0.25
    nt.links.new(big.outputs["Fac"], mixn.inputs["A"])
    nt.links.new(fine.outputs["Fac"], mixn.inputs["B"])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    lo = 1.0 - fold
    ramp.color_ramp.elements[0].position = 0.3
    ramp.color_ramp.elements[1].position = 0.7
    ramp.color_ramp.elements[0].color = (rgb[0] * lo, rgb[1] * lo, rgb[2] * lo, 1)
    ramp.color_ramp.elements[1].color = (rgb[0], rgb[1], rgb[2], 1)
    nt.links.new(mixn.outputs["Result"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], p.inputs["Base Color"])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.25
    nt.links.new(fine.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], p.inputs["Normal"])
    m["fold"] = fold
    return m


def mat_wood(name, rgb, rough=0.7):
    m = mat_plain(name, rgb, 0.0, rough)
    rgb = lin(rgb)
    nt, p = _bsdf(m)
    tc = nt.nodes.new("ShaderNodeTexCoord")
    wave = nt.nodes.new("ShaderNodeTexWave")
    wave.wave_type = "BANDS"
    wave.inputs["Scale"].default_value = 18.0
    wave.inputs["Distortion"].default_value = 6.0
    wave.inputs["Detail"].default_value = 4.0
    nt.links.new(tc.outputs["Object"], wave.inputs["Vector"])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (rgb[0] * 0.65, rgb[1] * 0.62, rgb[2] * 0.6, 1)
    ramp.color_ramp.elements[1].color = (rgb[0], rgb[1], rgb[2], 1)
    nt.links.new(wave.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], p.inputs["Base Color"])
    return m


def mat_leather(name, rgb):
    m = mat_plain(name, rgb, 0.0, 0.62)
    rgb = lin(rgb)
    nt, p = _bsdf(m)
    nz = _noise(nt, 40.0, 6.0)
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (rgb[0] * 0.7, rgb[1] * 0.68, rgb[2] * 0.66, 1)
    ramp.color_ramp.elements[1].color = (rgb[0] * 1.1, rgb[1] * 1.08, rgb[2] * 1.05, 1)
    nt.links.new(nz.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], p.inputs["Base Color"])
    return m


# ---------------------------------------------------------------- 渲染检查（Cycles CPU，小图）
def render(path, target, dist=3.2, height=None, yaw=35.0, size=(560, 640), lens=50, samples=20, objs=None):
    sc = bpy.context.scene
    cam = bpy.data.objects.get("_cam")
    if not cam:
        cam = link(bpy.data.objects.new("_cam", bpy.data.cameras.new("_cam")))
        sun = link(bpy.data.objects.new("_sun", bpy.data.lights.new("_sun", "SUN")))
        sun.rotation_euler = (math.radians(52), 0, math.radians(28))
        sun.data.energy = 3.2
        sun.data.angle = math.radians(4)
        w = bpy.data.worlds.new("_w")
        sc.world = w
        w.use_nodes = True
        w.node_tree.nodes["Background"].inputs[0].default_value = (0.56, 0.62, 0.70, 1)
        w.node_tree.nodes["Background"].inputs[1].default_value = 0.9
    sc.camera = cam
    t = Vector(target)
    h = height if height is not None else t.z
    a = math.radians(yaw)
    cam.location = Vector((t.x + dist * math.sin(a), t.y - dist * math.cos(a), h))
    cam.rotation_euler = (t - cam.location).to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens
    sc.render.engine = "CYCLES"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    sc.cycles.device = "CPU"
    sc.render.resolution_x, sc.render.resolution_y = size
    sc.render.filepath = path
    sc.view_settings.view_transform = "AgX"
    if objs is not None:
        keep = set(objs) | {cam, bpy.data.objects.get("_sun")}
        hidden = []
        for o in bpy.data.objects:
            if o.type in ("MESH",) and o not in keep and not o.hide_render:
                o.hide_render = True
                hidden.append(o)
        bpy.ops.render.render(write_still=True)
        for o in hidden:
            o.hide_render = False
    else:
        bpy.ops.render.render(write_still=True)
