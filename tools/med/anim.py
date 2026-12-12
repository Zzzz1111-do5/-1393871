# 「铁冠」士兵动作：Universal Animation Library 1 / 2（CC0）里挑的 + 用 IK 新做的（弓、矛、骑乘），合成一个只带骨架和动作的 glb，
#   再由 tools/med/anim2lua.py 转成游戏里的 MedAnim.lua。
#   blender -b --disable-autoexec --python tools/med/anim.py -- <素材根目录> <men 输出目录（_men.blend、men_info.json）> <输出 anim.glb> [--preview 目录] [--only 名,名]
# 新做的动作（24 帧 / 秒，和动作库一样）：
#   spear_idle 矛竖着拄在右胯前；spear_ready 举矛过肩、矛尖朝前（盾举在胸前）；spear_thrust 往前刺一下再收回；spear_brace 蹲下、矛尾抵地斜指向前（防骑兵）
#   bow_volley 抛射一轮（从箭袋抽箭 → 搭弦 → 拉满 → 撒放 → 收手；弓弦中点、箭跟着右手走）；bow_direct 平射一轮
#   ride 骑在马上（腿夹马、脚在马镫里，左手拉缰）；ride_lance 骑枪夹在右腋下
# 照搬的：idle、idle_guard（举盾待命）、idle_sword、walk、march（齐步）、jog、run（冲锋）、攻击几套、格挡、盾挡、盾被打开、推挤、
#   受击、击倒、起身、死亡（+ 镜像的一份，倒的方向不一样）……见下面 LIB
import bpy, sys, os, math, json
from mathutils import Vector, Matrix, Quaternion
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import medlib as L
import rigkit as K

A = L.ARGV
X, MEN, OUT = A[0], A[1], A[2]
PREVIEW = None
ONLY = None
i = 3
while i < len(A):
    if A[i] == "--preview":
        PREVIEW = A[i + 1]
        i += 1
    elif A[i] == "--only":
        ONLY = set(A[i + 1].split(","))
        i += 1
    i += 1
P = L.paths(X)
INFO = json.load(open(os.path.join(MEN, "men_info.json")))
bpy.ops.wm.open_mainfile(filepath=os.path.join(MEN, "_men.blend"))
RIG = bpy.data.objects["MedRig"]
RIG.animation_data_create()
SC = bpy.context.scene
SC.render.fps = 24
ACT = K.load_actions(P["ual1"])
ACT.update(K.load_actions(P["ual2"]))

F = Vector((0, -1, 0))     # 角色正前方
U = Vector((0, 0, 1))
R = F.cross(U)             # 角色右手边（-x）
FPS = 24

# 动作库里直接用的：名 → （源动作……）多个源首尾接起来（攻击 + 收招）；mirror = 左右镜像一份
LIB = {
    "idle": ["Idle_Loop"], "idle_guard": ["Idle_Shield_Loop"], "idle_sword": ["Sword_Idle"],
    "walk": ["Walk_Loop"], "march": ["Walk_Formal_Loop"], "jog": ["Jog_Fwd_Loop"], "run": ["Sprint_Loop"],
    "atk_a": ["Sword_Regular_A", "Sword_Regular_A_Rec"], "atk_b": ["Sword_Regular_B", "Sword_Regular_B_Rec"], "atk_c": ["Sword_Regular_C"],
    "atk_heavy": ["Sword_Heavy_Combo"], "atk_lunge": ["Sword_Dash"], "bash": ["Shield_Dash"], "hook": ["Melee_Hook", "Melee_Hook_Rec"],
    "block": ["Sword_Block"], "shield_hit": ["Shield_OneShot"], "shield_break": ["Idle_Shield_Break"], "push": ["Push_Loop"],
    "throw": ["OverhandThrow"], "hit_a": ["Hit_Chest"], "hit_b": ["Hit_Head"], "knock": ["Hit_Knockback"], "getup": ["LayToIdle"],
    "die_a": ["Death01"], "shout": ["Idle_Rail_Call"], "crouch": ["Crouch_Idle_Loop"],
}
MIRROR = {"die_b": "die_a", "knock_b": "knock"}
EVENTS = {}   # 名 → {事件: 秒}（命中帧、撒放帧……写进 MedAnim）


def clean_name(n):
    return n


def concat(name, srcs):
    """几个动作首尾接成一个（后一个整体往后挪）。"""
    out = bpy.data.actions.new(name)
    off = 0.0
    for a in srcs:
        f0, f1 = a.frame_range
        for fc in a.fcurves:
            dst = out.fcurves.find(fc.data_path, index=fc.array_index) or out.fcurves.new(fc.data_path, index=fc.array_index, action_group=fc.group.name if fc.group else "")
            for kp in fc.keyframe_points:
                dst.keyframe_points.insert(kp.co[0] - f0 + off, kp.co[1], options={"FAST"})
        off += (f1 - f0) + 1
    for fc in out.fcurves:
        fc.update()
    out.use_fake_user = True
    return out


def static_action(src, frame, name):
    """把 src 在 frame 那一帧的姿势做成只有一帧的动作（新做的动作拿它当底子：腿、躯干、头照它，手臂交给 IK）。"""
    RIG.animation_data.action = src
    SC.frame_set(int(frame))
    out = bpy.data.actions.new(name)
    RIG.animation_data.action = out
    for pb in RIG.pose.bones:
        pb.rotation_mode = "QUATERNION"
    # 读 src 那一帧的值：重新设回 src 评估再抄
    vals = {}
    RIG.animation_data.action = src
    SC.frame_set(int(frame))
    for pb in RIG.pose.bones:
        vals[pb.name] = (pb.location.copy(), pb.rotation_quaternion.copy())
    RIG.animation_data.action = out
    for pb in RIG.pose.bones:
        loc, rot = vals[pb.name]
        pb.location = loc
        pb.rotation_quaternion = rot
        pb.keyframe_insert("location", frame=0)
        pb.keyframe_insert("rotation_quaternion", frame=0)
    out.use_fake_user = True
    return out


def set_root_yaw(act, deg):
    """整个人绕脚下原点转（弓手侧身）：root 骨的旋转键。"""
    if abs(deg) < 1e-3:
        return
    RIG.animation_data.action = act
    pb = RIG.pose.bones["root"]
    ax = (RIG.data.bones["root"].matrix_local.to_3x3().inverted() @ U).normalized()
    pb.rotation_mode = "QUATERNION"
    pb.rotation_quaternion = Quaternion(ax, math.radians(deg))
    pb.keyframe_insert("rotation_quaternion", frame=0)


# ---------------------------------------------------------------- IK 架子：两只手（IK + 手的朝向）、两条腿（IK）、弓弦 / 箭两根骨的跟随
def empty(name):
    e = bpy.data.objects.get(name)
    if not e:
        e = L.link(bpy.data.objects.new(name, None))
    e.rotation_mode = "QUATERNION"
    return e


E = {}
for sd in ("l", "r"):
    E["h" + sd] = empty("T_hand_" + sd)
    E["e" + sd] = empty("P_elbow_" + sd)
    E["f" + sd] = empty("T_foot_" + sd)
    E["k" + sd] = empty("P_knee_" + sd)
E["nock"] = empty("T_nock")      # 右手拳心（弦挂在这儿）
E["grip"] = empty("T_grip")      # 左手拳心（弓把）


def add_constraints():
    for sd in ("l", "r"):
        lo = RIG.pose.bones["lowerarm_" + sd]
        ik = lo.constraints.new("IK")
        ik.name = "ik"
        ik.target = E["h" + sd]
        ik.pole_target = E["e" + sd]
        ik.chain_count = 2
        ik.use_tail = True
        ik.influence = 0.0
        cr = RIG.pose.bones["hand_" + sd].constraints.new("COPY_ROTATION")
        cr.name = "rot"
        cr.target = E["h" + sd]
        cr.influence = 0.0
        ca = RIG.pose.bones["calf_" + sd].constraints.new("IK")
        ca.name = "ik"
        ca.target = E["f" + sd]
        ca.pole_target = E["k" + sd]
        ca.chain_count = 2
        ca.use_tail = True
        ca.influence = 0.0
    sb = RIG.pose.bones["bowstring"].constraints.new("COPY_LOCATION")
    sb.name = "follow"
    sb.target = E["nock"]
    sb.influence = 0.0
    ab = RIG.pose.bones["arrow"]
    c1 = ab.constraints.new("COPY_LOCATION")
    c1.name = "follow"
    c1.target = E["nock"]
    c1.influence = 0.0
    c2 = ab.constraints.new("DAMPED_TRACK")
    c2.name = "aim"
    c2.target = E["grip"]
    c2.track_axis = "TRACK_Y"
    c2.influence = 0.0


add_constraints()


def con(bone, name):
    return RIG.pose.bones[bone].constraints[name]


def calibrate_poles():
    """IK 的 pole_angle：在一个手肘 / 膝盖本来就弯着的姿势里试四个角度，哪个让关节离原位最近就用哪个。"""
    base = static_action(ACT["Sword_Idle"], 10, "_calib")
    RIG.animation_data.action = base
    SC.frame_set(0)
    res = {}
    for kind, chain, tip, mid in (("arm", "lowerarm_", "hand_", "lowerarm_"), ("leg", "calf_", "foot_", "calf_")):
        for sd in ("l", "r"):
            SC.frame_set(0)
            pbs = RIG.pose.bones
            sh = (pbs[("upperarm_" if kind == "arm" else "thigh_") + sd].head).copy()
            el = pbs[mid + sd].head.copy()
            wr = pbs[tip + sd].head.copy()
            midp = (sh + wr) * 0.5
            out = (el - midp)
            if out.length < 1e-4:
                out = Vector((0, -1, 0)) if kind == "leg" else Vector((0, 1, 0))
            tgt = E[("h" if kind == "arm" else "f") + sd]
            pole = E[("e" if kind == "arm" else "k") + sd]
            tgt.location = wr
            pole.location = el + out.normalized() * 0.5
            c = con(chain + sd, "ik")
            c.influence = 1.0
            best = None
            for ang in (0, 90, -90, 180):
                c.pole_angle = math.radians(ang)
                bpy.context.view_layer.update()
                d = (pbs[mid + sd].head - el).length
                if best is None or d < best[0]:
                    best = (d, ang)
            c.pole_angle = math.radians(best[1])
            c.influence = 0.0
            res[kind + sd] = best
    bpy.context.view_layer.update()
    bpy.data.actions.remove(base)
    print("poles", res)
    return res


POLES = calibrate_poles()

H = {sd: {k: Vector(v) for k, v in INFO["hand"][sd].items()} for sd in ("l", "r")}
REST_HAND = {sd: RIG.data.bones["hand_" + sd].matrix_local.to_3x3() for sd in ("l", "r")}


def frame3(d, a):
    e1 = d.normalized()
    e2 = (a - e1 * a.dot(e1)).normalized()
    e3 = e1.cross(e2)
    return Matrix((e1, e2, e3)).transposed()


def hand_pose(sd, fist, axis, palm):
    """要拳心在 fist、握柄方向 axis、手心大致朝 palm：返回手腕（IK 目标）位置和手骨的世界朝向。"""
    Q = frame3(axis, palm) @ frame3(H[sd]["axis"], H[sd]["palm"]).transposed()
    rot = Q @ REST_HAND[sd]
    wrist = fist - Q @ (H[sd]["fist"] - H[sd]["wrist"])
    return wrist, rot.to_quaternion(), Q


def key_hand(sd, f, fist, axis, palm, elbow_dir=None, infl=1.0):
    wrist, q, Q = hand_pose(sd, Vector(fist), Vector(axis), Vector(palm))
    e = E["h" + sd]
    e.location = wrist
    e.rotation_quaternion = q
    e.keyframe_insert("location", frame=f)
    e.keyframe_insert("rotation_quaternion", frame=f)
    sh = RIG.pose.bones["upperarm_" + sd].head
    p = E["e" + sd]
    ed = Vector(elbow_dir) if elbow_dir is not None else (Vector((0.0, 0.25, -1.0)) + (Vector((1, 0, 0)) if sd == "l" else Vector((-1, 0, 0))) * 0.6)
    p.location = (sh + wrist) * 0.5 + ed.normalized() * 0.6
    p.keyframe_insert("location", frame=f)
    for c, n in ((con("lowerarm_" + sd, "ik"), infl), (con("hand_" + sd, "rot"), infl)):
        c.influence = n
        c.keyframe_insert("influence", frame=f)
    # 拳心 / 弓把跟着放（弓弦、箭对着它们）
    if sd == "r":
        E["nock"].location = Vector(fist)
        E["nock"].keyframe_insert("location", frame=f)
    else:
        E["grip"].location = Vector(fist)
        E["grip"].keyframe_insert("location", frame=f)


def key_foot(sd, f, ankle, knee_dir=(0, -1, 0.15), infl=1.0):
    e = E["f" + sd]
    e.location = Vector(ankle)
    e.keyframe_insert("location", frame=f)
    th = RIG.pose.bones["thigh_" + sd].head
    p = E["k" + sd]
    p.location = (th + Vector(ankle)) * 0.5 + Vector(knee_dir).normalized() * 0.6
    p.keyframe_insert("location", frame=f)
    c = con("calf_" + sd, "ik")
    c.influence = infl
    c.keyframe_insert("influence", frame=f)


def key_infl(bone, cname, f, v, const=True):
    c = con(bone, cname)
    c.influence = v
    c.keyframe_insert("influence", frame=f)


def reset_rig_anim():
    for e in E.values():
        e.animation_data_clear()
    for pb in RIG.pose.bones:
        for c in pb.constraints:
            c.influence = 0.0


def constant_interp(act, path_has):
    for fc in act.fcurves:
        if path_has in fc.data_path:
            for kp in fc.keyframe_points:
                kp.interpolation = "CONSTANT"


def bake(name, base, f0, f1):
    """在 base 动作上（腿、躯干照它）把 IK / 约束的结果逐帧烤成新动作 name。"""
    RIG.animation_data.action = base
    bpy.context.view_layer.objects.active = RIG
    for o in bpy.context.selected_objects:
        o.select_set(False)
    RIG.select_set(True)
    bpy.ops.object.mode_set(mode="POSE")
    bpy.ops.pose.select_all(action="SELECT")
    bpy.ops.nla.bake(frame_start=f0, frame_end=f1, step=1, only_selected=False, visual_keying=True, clear_constraints=False,
                     use_current_action=False, bake_types={"POSE"})
    bpy.ops.object.mode_set(mode="OBJECT")
    act = RIG.animation_data.action
    act.name = name
    act.use_fake_user = True
    return act


def posed(bone, at="head"):
    pb = RIG.pose.bones[bone]
    return (pb.head if at == "head" else pb.tail).copy()


def xform_rest_point(bone, p):
    """静止姿势里挂在 bone 上的点 p，在当前姿势里到了哪。"""
    pb = RIG.pose.bones[bone]
    M = pb.matrix @ RIG.data.bones[bone].matrix_local.inverted()
    return M @ Vector(p)


CUSTOM = {}


# ---------------------------------------------------------------- 矛
def spear_clips():
    # 拄矛：Idle_Loop 底子，右手在右胯前握竖矛
    base = static_action(ACT["Idle_Loop"], 0, "_b_spear_idle")
    reset_rig_anim()
    RIG.animation_data.action = base
    SC.frame_set(0)
    key_hand("r", 0, (-0.22, -0.17, 1.02), (0, 0.05, 1), (1, 0, 0), elbow_dir=(-0.4, 0.6, -0.6))
    key_hand("r", 24, (-0.22, -0.17, 1.02), (0, 0.05, 1), (1, 0, 0), elbow_dir=(-0.4, 0.6, -0.6))
    CUSTOM["spear_idle"] = bake("spear_idle", base, 0, 24)

    # 举矛过肩（作战）：举盾待命的底子，右拳在右肩前上方，矛尖朝前略下
    base = static_action(ACT["Idle_Shield_Loop"], 20, "_b_spear_ready")
    reset_rig_anim()
    RIG.animation_data.action = base
    SC.frame_set(0)
    sh = posed("upperarm_r")
    rdy = sh + Vector((-0.04, -0.14, 0.26))
    ax = Vector((0.04, -1, -0.16)).normalized()
    key_hand("r", 0, rdy, ax, R, elbow_dir=(-0.8, 0.3, -0.6))
    key_hand("r", 24, rdy, ax, R, elbow_dir=(-0.8, 0.3, -0.6))
    CUSTOM["spear_ready"] = bake("spear_ready", base, 0, 24)

    # 刺：0 举着 → 5 往后引 → 10 刺出去（前伸 0.45 米、略往下）→ 12 停一下 → 22 收回
    reset_rig_anim()
    RIG.animation_data.action = base
    SC.frame_set(0)
    back = rdy + Vector((0.0, 0.16, 0.02))
    out = rdy + Vector((0.03, -0.46, -0.1))
    ax2 = Vector((0.03, -1, -0.24)).normalized()
    for f, p, a in ((0, rdy, ax), (5, back, ax), (10, out, ax2), (12, out + Vector((0, -0.02, 0)), ax2), (22, rdy, ax)):
        key_hand("r", f, p, a, R, elbow_dir=(-0.8, 0.3, -0.6))
    CUSTOM["spear_thrust"] = bake("spear_thrust", base, 0, 22)
    EVENTS["spear_thrust"] = {"hit": 10 / FPS}

    # 蹲下顶矛（防骑兵）：蹲姿底子；右拳在右膝前低处，矛尖斜向上 28°；左手举盾挡在前面
    base = static_action(ACT["Crouch_Idle_Loop"], 0, "_b_spear_brace")
    reset_rig_anim()
    RIG.animation_data.action = base
    SC.frame_set(0)
    kz = posed("calf_r").z
    fist = Vector((-0.2, -0.3, kz + 0.12))
    a = Vector((0.06, -math.cos(math.radians(28)), math.sin(math.radians(28)))).normalized()
    shl = posed("upperarm_l")
    for f in (0, 24):
        key_hand("r", f, fist, a, Vector((1, 0, 0)), elbow_dir=(-0.6, 0.5, -0.5))
        key_hand("l", f, shl + Vector((-0.08, -0.36, -0.14)), U, Vector((0, 1, 0)), elbow_dir=(0.8, 0.1, -0.6))
    CUSTOM["spear_brace"] = bake("spear_brace", base, 0, 24)


# ---------------------------------------------------------------- 弓
def bow_clip(name, pitch_deg, base_src="Spell_Simple_Idle_Loop"):
    base = static_action(ACT[base_src], 0, "_b_" + name)
    RIG.animation_data.action = base
    SC.frame_set(0)
    # 侧身：左臂（肩 → 手）水平方向转到正前方
    d = posed("hand_l") - posed("upperarm_l")
    d.z = 0
    yaw = math.degrees(math.atan2(d.x, -d.y)) if d.length > 1e-4 else 0.0
    set_root_yaw(base, -yaw)
    reset_rig_anim()
    RIG.animation_data.action = base
    SC.frame_set(0)
    shl = posed("upperarm_l")
    head = posed("Head")
    pt = math.radians(pitch_deg)
    aim = (F * math.cos(pt) + U * math.sin(pt)).normalized()
    up_perp = (U - aim * U.dot(aim)).normalized()
    cant = Quaternion(aim, math.radians(-10))
    bow_ax = cant @ up_perp                         # 弓的长轴：竖直略往右歪
    left_palm = aim.cross(up_perp)                  # 左手心朝右（-x）
    grip = shl + aim * 0.60 + R * 0.02              # 左手（弓把）伸直
    grip_low = shl + Vector((0.0, -0.32, -0.42))    # 开始时弓在胸前偏低
    anchor = head + aim * 0.07 + R * 0.075 + Vector((0, 0, 0.02))   # 拉满时右拳靠在右下颌
    # 弦在弓上的静止位置（跟左手走）——右手搭弦时拳心要在这儿，跟随一接上就没有跳动
    mid0 = Vector(INFO["bow"]["mid"])
    # 箭袋口（跟 spine_03 走）
    nock0 = Vector(INFO["bow"]["arrow_nock"])
    ready_r = posed("upperarm_r") + Vector((0.05, -0.28, -0.3))
    draw_palm = -R                                   # 右手心朝脸（+x）
    # 关键帧
    keysL = [(0, grip_low), (10, grip_low + aim * 0.05), (22, grip), (39, grip), (44, grip + Vector((0, 0, -0.01))), (52, grip_low)]
    for f, p in keysL:
        key_hand("l", f, p, bow_ax if f >= 22 and f <= 44 else (U * 0.8 + F * 0.6).normalized(), left_palm if f >= 22 and f <= 44 else R, elbow_dir=(0.6, 0.3, -0.8))
    # 右手：0 准备 → 6 伸到箭袋 → 8 抽箭 → 16 搭到弦上 → 30 拉满 → 39 撒放 → 43 往后带 → 52 回到准备
    SC.frame_set(6)
    quiver = xform_rest_point("spine_03", nock0)
    SC.frame_set(16)
    string_at16 = xform_rest_point("hand_l", mid0)
    SC.frame_set(0)
    keysR = [(0, ready_r, U, R), (6, quiver + Vector((0, 0.02, 0.05)), Vector((0, 0.3, 1)), R),
             (9, quiver + Vector((0, -0.05, 0.16)), Vector((0, 0.3, 1)), R),
             (16, string_at16, up_perp, draw_palm), (30, anchor, up_perp, draw_palm), (38, anchor + aim * 0.005, up_perp, draw_palm),
             (39, anchor - aim * 0.02, up_perp, draw_palm), (43, anchor - aim * 0.13 + R * 0.04, up_perp, draw_palm), (52, ready_r, U, R)]
    for f, p, a, pm in keysR:
        key_hand("r", f, p, a, pm, elbow_dir=(-0.9, 0.4, 0.1) if 14 <= f <= 43 else (-0.6, 0.4, -0.7))
    # 跟随的开关：箭 8～39 跟右手（之外在箭袋里），弦 16～39 跟右手
    for bone, cn, on, off in (("arrow", "follow", 8, 39), ("arrow", "aim", 8, 39), ("bowstring", "follow", 16, 39)):
        key_infl(bone, cn, 0, 0.0)
        key_infl(bone, cn, on - 1, 0.0)
        key_infl(bone, cn, on, 1.0)
        key_infl(bone, cn, off - 1, 1.0)
        key_infl(bone, cn, off, 0.0)
    constant_interp(base, "constraints[\"follow\"]")
    constant_interp(base, "constraints[\"aim\"]")
    CUSTOM[name] = bake(name, base, 0, 52)
    EVENTS[name] = {"release": 39 / FPS, "nock": 16 / FPS}


# ---------------------------------------------------------------- 骑乘
def ride_clips():
    base = static_action(ACT["Driving_Loop"], 0, "_b_ride")
    RIG.animation_data.action = base
    SC.frame_set(0)
    pz = posed("pelvis").z
    reset_rig_anim()
    RIG.animation_data.action = base
    # 腿：大腿往两边分开夹住马肚子，小腿垂下、脚在马镫里（脚踝在胯下 0.5 米、两边各 0.3 米、略靠前）
    # 长马镫（骑士骑马腿几乎伸直往下）：脚踝在胯下 0.74 米、两边各 0.33 米
    for f in (0, 24):
        key_foot("l", f, (0.33, 0.0, pz - 0.74), knee_dir=(0.45, -1, 0.0))
        key_foot("r", f, (-0.33, 0.0, pz - 0.74), knee_dir=(-0.45, -1, 0.0))
        key_hand("l", f, (0.10, -0.36, pz + 0.30), R, U * -1, elbow_dir=(0.6, 0.6, -0.6))
        # 右手的兵器竖着（骑枪立着、剑扛着）
        key_hand("r", f, (-0.17, -0.30, pz + 0.22), Vector((0, -0.22, 1)).normalized(), Vector((1, 0, 0)), elbow_dir=(-0.6, 0.6, -0.6))
    CUSTOM["ride"] = bake("ride", base, 0, 24)
    reset_rig_anim()
    RIG.animation_data.action = base
    sh = posed("upperarm_r")
    lance_ax = Vector((0.12, -1, 0.02)).normalized()
    for f in (0, 24):
        key_foot("l", f, (0.33, 0.0, pz - 0.74), knee_dir=(0.45, -1, 0.0))
        key_foot("r", f, (-0.33, 0.0, pz - 0.74), knee_dir=(-0.45, -1, 0.0))
        key_hand("l", f, (0.10, -0.36, pz + 0.30), R, U * -1, elbow_dir=(0.6, 0.6, -0.6))
        key_hand("r", f, sh + Vector((0.02, -0.22, -0.30)), lance_ax, R, elbow_dir=(-0.4, 0.8, -0.4))
    CUSTOM["ride_lance"] = bake("ride_lance", base, 0, 24)
    EVENTS["ride"] = {"seat": pz}


# ---------------------------------------------------------------- 镜像（倒地的方向换一边）
def mirror_action(src, name):
    RIG.animation_data.action = src
    f0, f1 = [int(x) for x in src.frame_range]
    out = bpy.data.actions.new(name)
    out.use_fake_user = True
    bpy.context.view_layer.objects.active = RIG
    bpy.ops.object.mode_set(mode="POSE")
    poses = []
    for f in range(f0, f1 + 1):
        RIG.animation_data.action = src
        SC.frame_set(f)
        bpy.ops.pose.select_all(action="SELECT")
        bpy.ops.pose.copy()
        RIG.animation_data.action = out
        bpy.ops.pose.paste(flipped=True)
        for pb in RIG.pose.bones:
            pb.keyframe_insert("location", frame=f - f0)
            pb.keyframe_insert("rotation_quaternion", frame=f - f0)
    bpy.ops.object.mode_set(mode="OBJECT")
    return out


# ---------------------------------------------------------------- 做
FINAL = {}
for k, srcs in LIB.items():
    if ONLY and k not in ONLY:
        continue
    acts = [ACT[s] for s in srcs]
    FINAL[k] = concat("C_" + k, acts) if len(acts) > 1 else acts[0]
    if len(acts) == 1:
        FINAL[k] = acts[0].copy()
        FINAL[k].name = "C_" + k
        FINAL[k].use_fake_user = True
# 攻击的命中帧：右手（剑）/ 左手（盾击）挥得最快的那一帧（游戏里用它对齐对面的受击 / 格挡）
def peak(act, bone):
    RIG.animation_data.action = act
    f0, f1 = [int(x) for x in act.frame_range]
    prev, best = None, (0.0, f0)
    for f in range(f0, f1 + 1):
        SC.frame_set(f)
        p = RIG.pose.bones[bone].tail.copy()
        if prev is not None:
            v = (p - prev).length
            if v > best[0]:
                best = (v, f)
        prev = p
    return (best[1] - f0) / FPS


for k, bone in (("atk_a", "hand_r"), ("atk_b", "hand_r"), ("atk_c", "hand_r"), ("atk_heavy", "hand_r"), ("atk_lunge", "hand_r"),
                ("bash", "hand_l"), ("hook", "hand_l"), ("throw", "hand_r")):
    if k in FINAL:
        EVENTS.setdefault(k, {})["hit"] = round(peak(FINAL[k], bone), 3)

if not ONLY or ONLY & {"spear_idle", "spear_ready", "spear_thrust", "spear_brace"}:
    spear_clips()
if not ONLY or "bow_volley" in ONLY:
    bow_clip("bow_volley", 32)
if not ONLY or "bow_direct" in ONLY:
    bow_clip("bow_direct", 4)
if not ONLY or ONLY & {"ride", "ride_lance"}:
    ride_clips()
for k, v in CUSTOM.items():
    v.name = "C_" + k
    FINAL[k] = v
# 去掉约束、IK 物体
for pb in RIG.pose.bones:
    for c in list(pb.constraints):
        pb.constraints.remove(c)
for e in E.values():
    bpy.data.objects.remove(e, do_unlink=True)
for mk, src in MIRROR.items():
    if src in FINAL and (not ONLY or mk in ONLY):
        FINAL[mk] = mirror_action(FINAL[src], "C_" + mk)

json.dump({"events": EVENTS, "poles": {k: v[1] for k, v in POLES.items()}, "clips": sorted(FINAL.keys())}, open(OUT + ".json", "w"), indent=1)

# ---------------------------------------------------------------- 预览：每个新做的动作取几帧
if PREVIEW:
    os.makedirs(PREVIEW, exist_ok=True)
    for m in bpy.data.materials:
        if m.name.startswith("M_") and m.use_nodes:
            nt = m.node_tree
            p = nt.nodes.get("Principled BSDF")
            tex = [n for n in nt.nodes if n.type == "TEX_IMAGE" and n.image and n.image.name.endswith("_col.png")]
            if tex:
                mix = nt.nodes.new("ShaderNodeMix")
                mix.data_type = "RGBA"
                nt.links.new(tex[0].outputs["Alpha"], mix.inputs["Factor"])
                mix.inputs[6].default_value = (0.45, 0.05, 0.04, 1)
                nt.links.new(tex[0].outputs["Color"], mix.inputs[7])
                nt.links.new(mix.outputs[2], p.inputs["Base Color"])
    who = {"spear": "K_levy_a", "bow": "K_archer_a", "ride": "K_knight"}
    for k, act in FINAL.items():
        if k not in CUSTOM and k not in MIRROR:
            continue
        var = next((v for p, v in who.items() if k.startswith(p)), "K_maa_a")
        for o in bpy.data.objects:
            if o.type == "MESH":
                o.hide_render = o.name != var
        RIG.animation_data.action = act
        f0, f1 = [int(x) for x in act.frame_range]
        for j, f in enumerate(sorted(set([f0, f0 + (f1 - f0) // 4, f0 + (f1 - f0) // 2, f0 + 3 * (f1 - f0) // 4, f1]))):
            SC.frame_set(f)
            for yaw, tag in ((35, "a"), (-60, "b")):
                L.render(os.path.join(PREVIEW, "%s_%d%s.png" % (k, j, tag)), (0, 0, 0.95), dist=3.4, yaw=yaw, size=(220, 280), samples=6)

# ---------------------------------------------------------------- 导出：只留骨架 + 这些动作
keep = set(FINAL.values())
for a in list(bpy.data.actions):
    if a not in keep:
        bpy.data.actions.remove(a)
for o in list(bpy.data.objects):
    if o is not RIG:
        bpy.data.objects.remove(o, do_unlink=True)
RIG.animation_data.action = None
for pb in RIG.pose.bones:
    pb.rotation_quaternion = Quaternion()
    pb.location = Vector()
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_animations=True, export_animation_mode="ACTIONS", export_force_sampling=True,
                          export_frame_step=1, export_skins=False, export_yup=True, export_def_bones=False, export_rest_position_armature=True,
                          export_optimize_animation_size=False, export_reset_pose_bones=True)
print("ANIM DONE", len(FINAL), os.path.getsize(OUT))
