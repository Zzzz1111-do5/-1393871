# 把 anim.py / horse.py 导出的动作 glb 转成游戏里的 src/ReplicatedStorage/MedAnim.lua。
#   python3 -I tools/med/anim2lua.py <士兵 anim.glb> <anim.glb.json> <马 horse_anim.glb> <horse_info.json> <输出 MedAnim.lua>
# 数据：每个骨架（men 士兵、horse 马）的骨头名、父骨、静止姿势（glTF 坐标：y 朝上、人朝 +z、单位米）；
#   每个动作每帧每根骨头相对静止姿势的旋转 Δ = 静止⁻¹ × 动画（四元数，w ≥ 0 只存 x y z，每个分量 12 位 = 两个 base64 字符），
#   有位移的骨头（胯、马身、弓弦、箭……）另存位移 Δ（同样 12 位，按这个动作这根骨头的范围量化）。
#   游戏里：Bone.Transform = C × Δ × C⁻¹（C = 导入时坐标系的换算，开服时对比 Bone.CFrame 和这里的静止姿势自动认出来），位移再乘 1 米 = 多少格。
# 另外：locomotion 的自然速度（脚踩地时往后滑的速度，米 / 秒——游戏里按实际移动速度调播放速度，脚不打滑）、马背座位的轨迹（骑手跟着颠）。
import json, struct, sys, math
import numpy as np

B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
FPS = 24


def load_glb(path):
    data = open(path, "rb").read()
    magic, ver, length = struct.unpack_from("<III", data, 0)
    assert magic == 0x46546C67
    off = 12
    js = None
    binc = b""
    while off < length:
        clen, ctype = struct.unpack_from("<II", data, off)
        chunk = data[off + 8: off + 8 + clen]
        if ctype == 0x4E4F534A:
            js = json.loads(chunk.decode("utf-8"))
        elif ctype == 0x004E4942:
            binc = chunk
        off += 8 + clen
    return js, binc


def accessor(js, binc, i):
    a = js["accessors"][i]
    bv = js["bufferViews"][a["bufferView"]]
    comp = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[a["type"]]
    assert a["componentType"] == 5126, "只认 float"
    start = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    stride = bv.get("byteStride", 0) or comp * 4
    out = np.zeros((a["count"], comp), dtype=np.float64)
    for k in range(a["count"]):
        out[k] = struct.unpack_from("<%df" % comp, binc, start + k * stride)
    return out


def qmul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return np.array([aw * bx + ax * bw + ay * bz - az * by,
                     aw * by - ax * bz + ay * bw + az * bx,
                     aw * bz + ax * by - ay * bx + az * bw,
                     aw * bw - ax * bx - ay * by - az * bz])


def qinv(q):
    return np.array([-q[0], -q[1], -q[2], q[3]]) / np.dot(q, q)


def qrot(q, v):
    p = np.array([v[0], v[1], v[2], 0.0])
    r = qmul(qmul(q, p), qinv(q))
    return r[:3]


def slerp(a, b, t):
    d = np.dot(a, b)
    if d < 0:
        b = -b
        d = -d
    if d > 0.9995:
        r = a + (b - a) * t
        return r / np.linalg.norm(r)
    th = math.acos(min(1.0, d))
    s = math.sin(th)
    return (math.sin((1 - t) * th) * a + math.sin(t * th) * b) / s


def sample(times, vals, t, rot):
    if t <= times[0]:
        return vals[0]
    if t >= times[-1]:
        return vals[-1]
    k = int(np.searchsorted(times, t)) - 1
    k = max(0, min(k, len(times) - 2))
    u = (t - times[k]) / max(1e-9, times[k + 1] - times[k])
    if rot:
        return slerp(vals[k], vals[k + 1], u)
    return vals[k] + (vals[k + 1] - vals[k]) * u


def enc12(v, lo=-1.0, hi=1.0):
    q = int(round((min(hi, max(lo, v)) - lo) / (hi - lo) * 4095))
    return B64[q >> 6] + B64[q & 63]


def skeleton(js, names_keep=None):
    nodes = js["nodes"]
    parent = {}
    for i, n in enumerate(nodes):
        for c in n.get("children", []):
            parent[c] = i
    idx = {n.get("name"): i for i, n in enumerate(nodes)}
    return nodes, parent, idx


def rest_of(n):
    t = np.array(n.get("translation", [0, 0, 0]), dtype=np.float64)
    q = np.array(n.get("rotation", [0, 0, 0, 1]), dtype=np.float64)
    return t, q


def convert(js, binc, bones, clip_prefix, rename, loops, events, speed_bones=None, seat_bone=None):
    nodes, parent, idx = skeleton(js)
    for b in bones:
        assert b in idx, "骨头不在 glb 里：" + b
    rest = {b: rest_of(nodes[idx[b]]) for b in bones}
    # 骨架之外最上面那个节点（骨架物体本身）的变换（导出时一般是单位）
    out = {}
    for an in js.get("animations", []):
        name = an.get("name", "")
        key = rename(name)
        if not key:
            continue
        tracks = {}
        tmax = 0.0
        for ch in an["channels"]:
            node = ch["target"].get("node")
            path = ch["target"]["path"]
            if node is None or path not in ("rotation", "translation"):
                continue
            s = an["samplers"][ch["sampler"]]
            tt = accessor(js, binc, s["input"])[:, 0]
            vv = accessor(js, binc, s["output"])
            tracks[(nodes[node].get("name"), path)] = (tt, vv)
            tmax = max(tmax, float(tt[-1]))
        n = int(round(tmax * FPS)) + 1
        n = max(n, 2)
        rots = []
        poss = []
        local = {}   # 每帧每根骨头的局部 TRS（算正向运动学用）
        for b in bones:
            tr, qr = rest[b]
            rq = []
            pq = []
            for f in range(n):
                t = f / FPS
                if (b, "rotation") in tracks:
                    tt, vv = tracks[(b, "rotation")]
                    qa = sample(tt, vv, t, True)
                else:
                    qa = qr
                if (b, "translation") in tracks:
                    tt, vv = tracks[(b, "translation")]
                    ta = sample(tt, vv, t, False)
                else:
                    ta = tr
                local.setdefault(b, []).append((ta, qa))
                dq = qmul(qinv(qr), qa)
                dq = dq / np.linalg.norm(dq)
                if dq[3] < 0:
                    dq = -dq
                rq.append(dq)
                pq.append(qrot(qinv(qr), ta - tr))
            rots.append(rq)
            poss.append(pq)
        # 编码
        rs = []
        for rq in rots:
            arr = np.array(rq)
            if np.max(np.abs(arr[:, :3])) < 2e-4:
                rs.append("I")
            elif np.max(np.ptp(arr[:, :3], axis=0)) < 4e-4:
                rs.append("S" + "".join(enc12(v) for v in arr[0, :3]))
            else:
                rs.append("A" + "".join(enc12(v) for q in arr for v in q[:3]))
        ps = []
        prange = []
        for pq in poss:
            arr = np.array(pq)
            if np.max(np.abs(arr)) < 2e-4:
                ps.append("N")
                prange.append(None)
            else:
                lo = arr.min(axis=0) - 1e-4
                hi = arr.max(axis=0) + 1e-4
                if np.max(hi - lo) < 6e-4:
                    ps.append("S")
                    prange.append([round(float(x), 5) for x in (arr[0, 0], arr[0, 1], arr[0, 2])])
                else:
                    ps.append("A" + "".join(enc12(arr[f, k], lo[k], hi[k]) for f in range(n) for k in range(3)))
                    prange.append([round(float(x), 5) for x in list(lo) + list(hi)])
        clip = {"n": n, "loop": key in loops, "rot": rs, "pos": ps, "pr": prange}
        if key in events:
            clip["ev"] = events[key]
        # 正向运动学：模型空间的骨头位置（算脚下速度、马背座位）
        model = []
        for f in range(n):
            M = {}
            for b in bones:
                ta, qa = local[b][f]
                p = parent.get(idx[b])
                pn = nodes[p].get("name") if p is not None else None
                if pn in M:
                    pt, pq_ = M[pn]
                    M[b] = (pt + qrot(pq_, ta), qmul(pq_, qa))
                else:
                    M[b] = (np.array(ta, dtype=np.float64), np.array(qa, dtype=np.float64))
            model.append(M)
        if speed_bones and key in speed_bones:
            # 脚踩地时（离最低点 2 厘米内）往后滑的速度：人朝 +z
            vs = []
            for fb in speed_bones[key]:
                zs = [model[f][fb][0][1] for f in range(n)]
                lo_h = min(zs)
                for f in range(n - 1):
                    if zs[f] < lo_h + 0.02 and zs[f + 1] < lo_h + 0.02:
                        vs.append(-(model[f + 1][fb][0][2] - model[f][fb][0][2]) * FPS)
            if vs:
                clip["speed"] = round(float(np.median(vs)), 3)
        # 动作库带根运动的那份量出来的准确速度（UAL1_Standard_RM：walk / march 0.975、jog 5.357、run 8.25 米 / 秒）；马是按步幅估的
        SPEED = {"walk": 0.975, "march": 0.975, "jog": 5.357, "run": 8.25, "h_walk": 1.7, "h_gallop": 9.0}
        if key in SPEED:
            clip["speed"] = SPEED[key]
        if seat_bone:
            st = []
            for f in range(n):
                t_, q_ = model[f][seat_bone]
                if q_[3] < 0:
                    q_ = -q_
                st.append([round(float(x), 4) for x in list(t_) + list(q_[:3])])
            clip["seat"] = st
        out[key] = clip
    return out, rest, parent, idx, nodes


def lua_str(s):
    return '"' + s + '"'


def lua_val(v, ind=""):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        if isinstance(v, float):
            return ("%.5f" % v).rstrip("0").rstrip(".") if v != int(v) else str(int(v))
        return str(v)
    if isinstance(v, str):
        return lua_str(v)
    if v is None:
        return "false"
    if isinstance(v, list):
        return "{" + ", ".join(lua_val(x, ind) for x in v) + "}"
    if isinstance(v, dict):
        return "{" + ", ".join(("%s = %s" % (k, lua_val(x, ind))) if k.isidentifier() else ("[%s] = %s" % (lua_str(k), lua_val(x, ind))) for k, x in v.items()) + "}"
    raise TypeError(type(v))


def main():
    men_glb, men_json, horse_glb, horse_json, out_path = sys.argv[1:6]
    meta = json.load(open(men_json))
    hmeta = json.load(open(horse_json))
    MEN = ["root", "pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "Head", "clavicle_l", "upperarm_l", "lowerarm_l", "hand_l",
           "clavicle_r", "upperarm_r", "lowerarm_r", "hand_r", "thigh_l", "calf_l", "foot_l", "ball_l", "thigh_r", "calf_r", "foot_r", "ball_r",
           "bowstring", "arrow"]
    js, binc = load_glb(men_glb)
    loops = {"idle", "idle_guard", "idle_sword", "walk", "march", "jog", "run", "push", "shout", "crouch", "spear_idle", "spear_ready", "spear_brace", "ride", "ride_lance"}
    speedb = {k: ["ball_l", "ball_r"] for k in ("walk", "march", "jog", "run")}
    men, mrest, mparent, midx, mnodes = convert(js, binc, MEN, "C_", lambda n: n[2:] if n.startswith("C_") else None, loops, meta.get("events", {}), speedb)
    HB = ["root", "Body", "FrontLeg.R", "FrontUpLeg.R", "FrontLowLeg.R", "BackLeg.R", "BackUpLeg.R", "BackLowLeg.R",
          "FrontLeg.L", "FrontUpLeg.L", "FrontLowLeg.L", "BackLeg.L", "BackUpLeg.L", "BackLowLeg.L", "Back", "Tail1", "Tail2", "Tail3", "Tail4",
          "Shoulders", "Neck", "Head", "Hips", "Torso", "FrontFoot.R", "FrontFoot.L", "BackFoot.R", "BackFoot.L", "seat"]
    hjs, hbin = load_glb(horse_glb)
    hloops = {"h_idle", "h_walk", "h_walkslow", "h_gallop"}
    hspeed = {k: ["FrontFoot.R", "FrontFoot.L", "BackFoot.R", "BackFoot.L"] for k in ("h_walk", "h_walkslow", "h_gallop")}
    horse, hrest, hparent, hidx, hnodes = convert(hjs, hbin, HB, "", lambda n: n if n.startswith("h_") else None, hloops, {}, hspeed, "seat")

    def sk(bones, rest, parent, idx, nodes):
        par = []
        for b in bones:
            p = parent.get(idx[b])
            pn = nodes[p].get("name") if p is not None else None
            par.append(bones.index(pn) + 1 if pn in bones else 0)
        rs = [[round(float(x), 6) for x in list(rest[b][0]) + list(rest[b][1])] for b in bones]
        return {"bones": bones, "parent": par, "rest": rs}

    lines = ["--!optimize 2",
             "-- 「铁冠」动作数据（tools/med/anim2lua.py 生成，别手改）：士兵、战马的骨架和全部动作。",
             "--   素材：Quaternius Universal Animation Library 1 / 2（CC0）+ tools/med/anim.py 用 IK 新做的弓、矛、骑乘；马：Quaternius Farm Animals（CC0）。",
             "--   每个动作：n 帧（24 帧 / 秒）；rot[i] = 第 i 根骨头：I 不动 / S + 一帧 / A + 每帧（每帧 x y z 三个分量各两个 base64 字符，12 位，范围 −1～1，w = √(1−…)）；",
             "--   pos[i]：N 没位移 / S 固定（pr[i] = {x,y,z}）/ A 每帧（pr[i] = {最小 x,y,z, 最大 x,y,z}，按范围量化）；单位米，glTF 坐标（y 朝上、人朝 +z）。",
             "--   ev = 事件秒数（hit 命中、release 撒放……）；speed = 自然速度（米 / 秒）；马的 seat = 每帧马背座位 {x,y,z,qx,qy,qz}（模型空间）。",
             "local D = {}", "D.fps = %d" % FPS,
             "D.sk = " + lua_val({"men": sk(MEN, mrest, mparent, midx, mnodes), "horse": sk(HB, hrest, hparent, hidx, hnodes)}),
             "D.seatUp = " + lua_val(meta.get("events", {}).get("ride", {}).get("seat", 0.55)),
             "D.clips = {}"]
    total = 0
    for name, c in sorted(men.items()):
        c["sk"] = "men"
        lines.append("D.clips[%s] = %s" % (lua_str(name), lua_val(c)))
        total += c["n"]
    for name, c in sorted(horse.items()):
        c["sk"] = "horse"
        lines.append("D.clips[%s] = %s" % (lua_str(name), lua_val(c)))
        total += c["n"]
    lines.append("return D")
    src = "\n".join(lines) + "\n"
    open(out_path, "w").write(src)
    print("写好了", out_path, len(src), "字节，", len(men), "+", len(horse), "个动作，", total, "帧")
    for name, c in sorted(list(men.items()) + list(horse.items())):
        print(" ", name, c["n"], "帧", "speed", c.get("speed"), "ev", c.get("ev"))


main()
