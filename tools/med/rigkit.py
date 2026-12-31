# 中世纪素材管线：骨架相关——握拳、拳心位置、武器摆放、精简骨架（手指并进手、多余骨头删掉）、权重合并、动作导入。
import bpy, math, re
from mathutils import Vector, Matrix, Quaternion

# 游戏里用的骨头（Quaternius 通用骨架去掉手指、叶骨）+ 两根自加的：bowstring（弓弦中点，挂在左手下）、arrow（搭在弦上的那支箭，平时插在箭袋里，挂在 spine_03 下）
KEEP = ["root", "pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "Head",
        "clavicle_l", "upperarm_l", "lowerarm_l", "hand_l", "clavicle_r", "upperarm_r", "lowerarm_r", "hand_r",
        "thigh_l", "calf_l", "foot_l", "ball_l", "thigh_r", "calf_r", "foot_r", "ball_r"]
EXTRA = {"bowstring": "hand_l", "arrow": "spine_03"}

FINGERS = ["index", "middle", "ring", "pinky"]


def finger_dir(rig, side, f):
    b = rig.data.bones
    return (b[f + "_03_" + side].head_local - b[f + "_01_" + side].head_local).normalized()


def palm_normal(rig, side):
    """手心朝向（静止姿态）：拇指在手掌平面的哪一边就是手心那边。"""
    b = rig.data.bones
    h = b["hand_" + side].head_local
    d = (b["middle_01_" + side].head_local - h).normalized()
    k = (b["pinky_01_" + side].head_local - b["index_01_" + side].head_local).normalized()
    n = d.cross(k).normalized()
    t = b["thumb_02_" + side].head_local - h
    if t.dot(n) < 0:
        n = -n
    # 叉积的方向取拇指那边——拇指长在手心一侧下方，所以手心朝 n
    return n


def pose_grip(rig, curl=(58, 78, 52), thumb=(20, 28, 30), spread=0.0):
    """握拳：每节手指绕「指向 × 手心」那根轴往手心弯（同一根世界轴，父节转过以后子节的轴不变）。"""
    for side in ("l", "r"):
        n = palm_normal(rig, side)
        for fi, f in enumerate(FINGERS):
            d = finger_dir(rig, side, f)
            ax = d.cross(n).normalized()
            extra = [0, 2, 5, 8][fi]   # 小指那边弯得更紧一点，像真拳头
            for j, ang in enumerate(curl):
                bn = f + "_0" + str(j + 1) + "_" + side
                pb = rig.pose.bones[bn]
                la = (rig.data.bones[bn].matrix_local.to_3x3().inverted() @ ax).normalized()
                pb.rotation_mode = "QUATERNION"
                pb.rotation_quaternion = Quaternion(la, math.radians(ang + extra * (1 if j < 2 else 0.5)))
        # 拇指：整根转过去，指尖搭到食指、中指中节外面（拳头正面），再把后两节稍微扣一点
        bpy.context.view_layer.update()
        b = rig.data.bones
        B = rig.pose.bones["thumb_01_" + side].head.copy()
        T = rig.pose.bones["thumb_04_leaf_" + side].head.copy()
        Q = (rig.pose.bones["index_02_" + side].head + rig.pose.bones["middle_02_" + side].head) * 0.5 + n * 0.016
        qw = (T - B).rotation_difference(Q - B)
        R = b["thumb_01_" + side].matrix_local.to_3x3().to_quaternion()
        pb = rig.pose.bones["thumb_01_" + side]
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = R.inverted() @ qw @ R
        bpy.context.view_layer.update()
        td = (rig.pose.bones["thumb_03_" + side].head - rig.pose.bones["thumb_02_" + side].head).normalized()
        ax1 = td.cross(n).normalized()
        for j, ang in ((2, thumb[1]), (3, thumb[2])):
            bn = "thumb_0" + str(j) + "_" + side
            pb = rig.pose.bones[bn]
            # 父节已经转过：轴先换回静止时的方向再变到这一节的局部
            par = rig.pose.bones[bn].parent
            Rp = par.matrix.to_3x3() @ b[par.name].matrix_local.to_3x3().inverted()
            la = (b[bn].matrix_local.to_3x3().inverted() @ (Rp.inverted() @ ax1)).normalized()
            pb.rotation_mode = "QUATERNION"
            pb.rotation_quaternion = Quaternion(la, math.radians(ang * 0.6))
            bpy.context.view_layer.update()
    bpy.context.view_layer.update()


def posed_head(rig, bn):
    return rig.matrix_world @ rig.pose.bones[bn].head


def fist_center(rig, side):
    """拳心（握柄穿过的那个洞）：四指中节关节和指根关节围起来的中心，往手心偏一点。"""
    pts = [posed_head(rig, f + "_02_" + side) for f in FINGERS] + [posed_head(rig, f + "_01_" + side) for f in FINGERS]
    c = sum(pts, Vector()) / len(pts)
    return c


def fist_axis(rig, side):
    """握柄方向：食指根 → 小指根（拳眼朝前那头是食指 / 拇指这边）。返回从小指指向食指（握柄伸出拳眼的方向）。"""
    a = posed_head(rig, "index_01_" + side)
    b = posed_head(rig, "pinky_01_" + side)
    return (a - b).normalized()


def place(o, pos, x_to, y_to, z_to, scale):
    """把武器摆进拳心：武器自己的 x / y / z 轴分别对到世界里的 x_to / y_to / z_to（单位向量），scale 倍，原点（握点）放在 pos。"""
    m = Matrix((x_to, y_to, z_to)).transposed().to_4x4()
    o.matrix_world = Matrix.Translation(pos) @ m @ Matrix.Diagonal((scale, scale, scale, 1))


def apply_pose_to_meshes(rig, meshes):
    """把当前姿态（握拳）烤进网格，再把骨架摆回静止姿态。"""
    for o in meshes:
        mod = next((m for m in o.modifiers if m.type == "ARMATURE"), None)
        if not mod:
            continue
        with bpy.context.temp_override(object=o, active_object=o, selected_objects=[o], selected_editable_objects=[o]):
            bpy.ops.object.modifier_apply(modifier=mod.name)
        m2 = o.modifiers.new("Armature", "ARMATURE")
        m2.object = rig
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion()
        pb.location = Vector()
        pb.scale = Vector((1, 1, 1))
    bpy.context.view_layer.update()


def keep_parent(rig, bn):
    """bn 被删掉以后它的权重归哪根留下的骨头（往上找第一根留下的祖先）。"""
    b = rig.data.bones.get(bn)
    while b and b.name not in KEEP and b.name not in EXTRA:
        b = b.parent
    return b.name if b else "root"


def merge_weights(rig, o, limit=4):
    """顶点组并到精简骨架：删掉的骨头的权重加给它留下的祖先；每个顶点最多 4 根骨头（Roblox 蒙皮上限），再归一。"""
    names = {vg.index: vg.name for vg in o.vertex_groups}
    target = {}
    for i, n in names.items():
        target[i] = keep_parent(rig, n) if n in rig.data.bones else None
    acc = []
    for v in o.data.vertices:
        w = {}
        for g in v.groups:
            t = target.get(g.group)
            if t and g.weight > 0:
                w[t] = w.get(t, 0.0) + g.weight
        acc.append(w)
    for vg in list(o.vertex_groups):
        o.vertex_groups.remove(vg)
    vgs = {}
    for n in KEEP + list(EXTRA.keys()):
        vgs[n] = o.vertex_groups.new(name=n)
    for vi, w in enumerate(acc):
        items = sorted(w.items(), key=lambda kv: -kv[1])[:limit]
        s = sum(x for _, x in items)
        if s <= 0:
            items, s = [("pelvis", 1.0)], 1.0
        for n, x in items:
            if x / s >= 0.01:
                vgs[n].add([vi], x / s, "REPLACE")
    # 没用到的组删掉（导出文件小一点；骨头本身不删）
    used = set()
    for v in o.data.vertices:
        for g in v.groups:
            used.add(g.group)
    drop = [vg.name for vg in o.vertex_groups if vg.index not in used]   # 先记名字再删：删一个组后面的组号会往前挪
    for nm in drop:
        o.vertex_groups.remove(o.vertex_groups[nm])


def reduce_rig(rig, extra_pos):
    """删手指、叶骨；加 bowstring / arrow 两根（extra_pos[名] = (head, tail) 世界坐标）。"""
    bpy.context.view_layer.objects.active = rig
    for o in bpy.context.selected_objects:
        o.select_set(False)
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = rig.data.edit_bones
    for b in list(eb):
        if b.name not in KEEP:
            eb.remove(b)
    inv = rig.matrix_world.inverted()
    for n, par in EXTRA.items():
        h, t = extra_pos[n]
        b = eb.new(n)
        b.head = inv @ h
        b.tail = inv @ t
        b.parent = eb[par]
        b.use_connect = False
    bpy.ops.object.mode_set(mode="OBJECT")


def load_actions(path):
    """导入动作库（UAL），留下动作，把它带的人体模型、骨架删掉。返回 {动作名: action}。"""
    before = set(bpy.data.actions)
    objs_before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    new_objs = [o for o in bpy.data.objects if o not in objs_before]
    acts = {}
    for a in bpy.data.actions:
        if a not in before:
            nm = re.sub(r"_Armature(\.\d+)?$", "", a.name)
            a.use_fake_user = True
            acts[nm] = a
    for o in new_objs:
        o.animation_data_clear() if o.animation_data else None
        bpy.data.objects.remove(o, do_unlink=True)
    return acts
