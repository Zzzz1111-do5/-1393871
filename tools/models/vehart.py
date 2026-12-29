"""把一辆车（filmtex.py 烘好的模型 + 4096 贴图）压成一个包，放进地点文件，Studio 里现场解开、烤成真模型（客户端 VehArt.lua）。

  python tools/models/vehart.py veh/t90m air/j20_v6 … [k=3]      写 models/art/<kind>_<key>.art；k = 几张 1024 的图（不给就按大小自己定）
  python tools/models/vehart.py stores                          机载弹（models/stores/*.glb）
  python tools/models/vehart.py --list                          各包大小

每一步：
  1 一起动的块并成一块（车体、炮塔、炮、每个车轮、爆反组、舵面……），按名字用到的（履带、机枪、发光条）单独留着；车内的不要
  2 从外面怎么都看不见的面去掉（往四面打射线；炮塔、车轮、舵面各自只跟自己算，转开了也不露洞）
  3 重复的小件（履带板、螺栓、一样的车轮）只存一份 + 摆法
  4 减面：离原来不超过 3 毫米、法线不超过 5°；爆反砖和整组的爆反是同一份面
  5 贴图从 4096 的图集重新排进 k 张 1024：同一组的排在一起（一块网格只用一张图），看不见的不占地方
  6 网格 meshpack（MC2）、图 imgcodec（IC1），各自 Zstd；头上一段 JSON 写着每块怎么拼
依赖同 filmtex.py + meshoptimizer"""
import json, os, re, struct, sys, time
import numpy as np, numba as nb, cv2
from ctypes import c_float, c_size_t, c_uint, c_ubyte, POINTER, byref
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import imgcodec as ic, meshpack as mp
from embed import meta, vec, Rays, cosdirs, weld
from filmtex import _skyline, SAME
SRC = os.environ.get("FILMTEX", "/tmp/filmtex"); ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."); OUT = os.path.join(ROOT, "models", "art")
STEP, UVQ, N1 = 0.004, 1 / 2048, 1024      # 位置一格 1.4 毫米、贴图坐标半个像素
KEEP = ("k", "w", "mk", "mi", "ek", "eg", "eo", "lg", "lk", "hp", "ax", "m")      # 这些不一样的不并
def cc(I, n=None):
    from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
    n = I.max() + 1 if n is None else n; e = np.concatenate([I[:, :2], I[:, 1:]]); k, l = connected_components(coo_matrix((np.ones(len(e), np.int8), (e[:, 0], e[:, 1])), shape=(n, n)), directed=False); return l[I[:, 0]], k
def read_glb(path):
    b = open(path, "rb").read(); n = struct.unpack_from("<I", b, 12)[0]; J = json.loads(b[20:20 + n]); B = b[28 + n:]; T = {5126: np.float32, 5125: np.uint32, 5123: np.uint16}; W = dict(SCALAR=1, VEC2=2, VEC3=3)
    def acc(i): a = J["accessors"][i]; v = J["bufferViews"][a["bufferView"]]; w = W[a["type"]]; return np.frombuffer(B, T[a["componentType"]], a["count"] * w, v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, w)
    for nd in J["nodes"]:
        assert not (set(nd) & {"matrix", "rotation", "scale"}), nd
        o = np.array(nd.get("translation", (0, 0, 0)), float)
        if "mesh" not in nd: assert not np.any(o), nd; continue      # 只是个外壳
        for p in J["meshes"][nd["mesh"]]["primitives"]: a = p["attributes"]; F = acc(p["indices"]).reshape(-1, 3).astype(np.int64); yield nd["name"], acc(a["POSITION"]).astype(float)[F] + o, acc(a["NORMAL"]).astype(float)[F], (acc(a["TEXCOORD_0"]).astype(float)[F] if "TEXCOORD_0" in a else np.zeros((len(F), 3, 2)))

# ---------------------------------------------------------------- 1 归并
def named():
    """代码里按名字找的块：履带轮廓表、型号微调表、发光条"""
    s = open(os.path.join(ROOT, "src/ReplicatedStorage/VariantLooks.lua"), encoding="utf-8").read(); t = open(os.path.join(ROOT, "src/ReplicatedStorage/TrackLoops.lua"), encoding="utf-8").read(); trk = {m.group(1): set(re.findall(r'"(\w+)"', m.group(2))) for m in re.finditer(r"\n  (\w+) = \{[^\n]*?trk = \{([^}]*)\}", t)}; return trk, set(re.findall(r"\b([A-Z]\w*_\d+\w*)\b", s))
def gather(kind, key, log):
    src = SAME.get(key, (key,))[0]; info = meta(kind)["m"][src]; pre = ("V_" if kind == "veh" else "A_") + src + "__"; d = f"{SRC}/{kind}_{key}"; col = json.load(open(d + "/parts.json")); trk, vl = named(); trk = trk.get(key, set()); glow = set(info.get("glow") or {}); G = {}; T = []
    for name, P, N, UV in read_glb(d + "/model.glb"):
        nm = name[len(pre):]; p = info["parts"].get(nm); c = col.get(name, dict(c=[128, 128, 128], t=0))
        if p is None or p.get("old") or p.get("k") in ("cav", "int") or not len(P): continue      # inside：挖内腔时划进车内的，里头有外皮（99A 的炮塔顶、首上，M1A2 的炮塔顶）——留着，看不见的下面自己会去掉；坐进车里时照旧藏
        a = p.get("a"); flat = not c["t"]; clear = p.get("k") == "glass" or (a is not None and a < 0.97); own = nm in vl or nm in glow or p.get("k") in ("era", "radar") or key in ("aft", "tvc"); gk = (p["g"], "trk" if nm in trk else None, nm if own else None, tuple(json.dumps(p.get(x), sort_keys=True) for x in KEEP), (tuple(c["c"]), round(a, 2) if a is not None else (0.35 if p.get("k") == "glass" else None)) if flat or clear else None)
        q = G.setdefault(gk, dict(id=len(G), g=p["g"], trk=nm in trk, src=[], flat=flat or clear, col=c["c"], a=(a if a is not None else 0.35) if clear else None, k=p.get("k"), meta={x: p[x] for x in KEEP if p.get(x) is not None}, own=own, eg=p.get("eg"))); q["src"].append(nm); q.setdefault("cw", []).append((max(float(np.prod(vec(p["s"]))), 1e-6) ** (2 / 3), c["c"])); T.append((P, N, UV, np.full(len(P), q["id"])))
    P, N, UV, g = (np.concatenate(x) for x in zip(*T)); G2 = list(G.values())
    for q in G2:      # 并起来的那几块的平均色（按大小加权）：取色的地方用（贴图盖着看不见）
        if not q["flat"]: q["col"] = [int(round(sum(w * c[i] for w, c in q["cw"]) / sum(w for w, _ in q["cw"]))) for i in range(3)]
    if kind == "veh" and not trk: G2 = belt(key, G2, P, g, log)
    if kind == "veh" and not info.get("wheels"): G2, w = unfuse(key, info, G2, P, g, log); info = dict(info, art_wheels=w)
    if kind == "veh": G2 = detrack(key, G2, P, g, log)
    if kind == "veh" and key in MOVE: G2, las = carve(key, G2, P, g, log); info = dict(info, art_las=las)
    G = {i: q for i, q in enumerate(G2)}
    n = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]); a = np.linalg.norm(n, axis=1); ok = a > 1e-7; G = list(G.values()); log(f"{len(T)} 块 → {len(G)} 组，{ok.sum()} 面"); return info, G, P[ok], N[ok], UV[ok], g[ok], (n / np.maximum(a, 1e-12)[:, None])[ok], a[ok] / 2

def detrack(key, G, P, g, log):
    """履带组里混进来的车身件（M26 翼子板上的储物箱、99A 发动机舱盖的格栅板）：整件比履带上沿高出 11 厘米以上的还给车体——履带一转这一组是要藏起来的"""
    t = loops().get(key); C = looppath(t) if t else None; body_ = next((q for q in G if q["g"] == "Body" and not q["trk"] and not q["flat"]), None)
    if C is None or body_ is None: return G
    top = C[:, 1].max(); tot = 0
    for q in [q for q in G if q["trk"]]:
        ix = np.where(g == q["id"])[0]
        if not len(ix): continue
        _, i = np.unique(np.round(P[ix].reshape(-1, 3) / 0.002).astype(np.int64), axis=0, return_inverse=True); l, k = cc(i.reshape(-1, 3)); y = P[ix][..., 1]; lo = np.full(k, 1e9); hi = -lo; np.minimum.at(lo, l, y.min(1)); np.maximum.at(hi, l, y.max(1)); bad = ((lo + hi) / 2 > top + 0.30)[l]
        if bad.any() and not bad.all(): G = G + [dict(q, id=len(G), trk=False, src=[f"Unt{len(G)}"], own=False, meta={}, k=None)]; g[ix[bad]] = len(G) - 1; tot += bad.sum()
    if tot: log(f"履带组里混进来的车身件还给车体：{tot} 面")
    return G

# 炮塔顶上自己会转的装置：方盒子（米，x0 x1 y0 y1 z0 z1）里的整件拆出来单独一组——底座转、机头俯仰；转轴（米）
MOVE = dict(ztz99a2=[("Las", (-.67, -.21, 2.27, 2.57, .47, .91), (-.436, 2.33, .690)), ("LasH", (-.72, -.16, 2.55, 2.80, .45, .86), (-.436, 2.672, .690))])
def carve(key, G, P, g, log):
    out = {}
    for nm, b, piv in MOVE[key]:
        ix = np.where(np.isin(g, [q["id"] for q in G if q["g"] == "Turret" and q["k"] is None]))[0]; _, i = np.unique(np.round(P[ix].reshape(-1, 3) / 0.002).astype(np.int64), axis=0, return_inverse=True); l, k = cc(i.reshape(-1, 3)); X = P[ix].reshape(-1, 3) / 2.8; lt = np.repeat(l, 3); hi = np.full((k, 3), -1e9); lo = -hi; np.maximum.at(hi, lt, X); np.minimum.at(lo, lt, X); ok = (lo > [b[0], b[2], b[4]]).all(1) & (hi < [b[1], b[3], b[5]]).all(1); f = ok[l]
        for q in [q for q in G if q["g"] == "Turret" and q["k"] is None]:
            z = f & (g[ix] == q["id"])
            if z.any(): G = G + [dict(q, id=len(G), g=nm, src=[f"{nm}{len(G)}"], own=False, meta={}, trk=False)]; g[ix[z]] = len(G) - 1
        out["p" if nm == "Las" else "g"] = [round(x * 2.8, 4) for x in piv]; log(f"  {nm} 拆出来 {f.sum()} 面")
    return G, out

def loops():
    t = open(os.path.join(ROOT, "src/ReplicatedStorage/TrackLoops.lua"), encoding="utf-8").read(); return {m.group(1): m.group(2) for m in re.finditer(r"\n  (\w+) = (\{[^\n]*\})", t)}
def loopnum(t, k): r = re.search(r"\b" + k + r" = (-?[\d.]+)", t); return float(r.group(1)) if r else None
def looppath(t):
    """履带轮廓（z, y）一圈，同 Tracks.lua；上面一段量不准的返回 None"""
    nums = lambda k: (lambda m: np.array([float(x) for x in m.group(1).split(",")]).reshape(-1, 2) if m else None)(re.search(r"\b" + k + r" = \{ ([^}]*) \}", t)); lp = nums("loop")
    if lp is not None and len(lp) >= 4: return lp
    L = nums("pts"); top = loopnum(t, "top") or 3; z0, z1 = loopnum(t, "z0"), loopnum(t, "z1"); u = lambda v: v / max(np.linalg.norm(v), 1e-9)
    if z0 is None or z1 is None or z1 - z0 <= 1: return None
    def arc(p0, t0, p3, t3): ch = np.linalg.norm(p3 - p0); th = np.arccos(np.clip(t0 @ t3, -1, 1)); k = ch * (4 / 3) * np.tan(th / 4) / (2 * np.sin(th / 2)) if th > 1e-3 else ch / 3; a, b = p0 + t0 * k, p3 - t3 * k; q = np.linspace(0, 1, 14)[1:-1, None]; return (1 - q) ** 3 * p0 + 3 * (1 - q) ** 2 * q * a + 3 * (1 - q) * q * q * b + q ** 3 * p3
    T = np.array([[z1, top], [z0, top]]); W = np.array([-1., 0]); return np.concatenate([L, arc(L[-1], u(L[-1] - L[-2]), T[0], W), T, arc(T[1], W, L[0], u(L[1] - L[0]))])
def belt(key, G, P, g, log):
    """履带和车身粘在一块的：整件都贴着履带轮廓的小件（除了圆的托带轮）拆出来单独一组，套上会转的履带板时才藏得掉"""
    t = loops().get(key); C = looppath(t) if t else None
    if C is None: return G
    xi, xo = loopnum(t, "bxi") or loopnum(t, "xi"), loopnum(t, "bxo") or loopnum(t, "xo"); ix = np.where(np.isin(g, [q["id"] for q in G if q["g"] == "Body" and not q["flat"] and q["k"] is None and not q["own"]]))[0]; _, i = np.unique(np.round(P[ix].reshape(-1, 3) / 0.002).astype(np.int64), axis=0, return_inverse=True); l, k = cc(i.reshape(-1, 3)); X = P[ix].reshape(-1, 3); lt = np.repeat(l, 3); d = np.full(len(X), 9.)
    for a, b in zip(C, np.roll(C, -1, 0)): e = b - a; s = np.clip(((X[:, [2, 1]] - a) @ e) / max(e @ e, 1e-9), 0, 1); d = np.minimum(d, np.linalg.norm(X[:, [2, 1]] - a - s[:, None] * e, axis=1))
    mx = lambda v, f=0.: (lambda o: (np.maximum.at(o, lt, v), o)[1])(np.full(k, f)); hi = np.stack([mx(X[:, j], -99.) for j in range(3)], 1); lo = -np.stack([mx(-X[:, j], -99.) for j in range(3)], 1); mid = (hi + lo) / 2; r = np.hypot(X[:, 1] - mid[lt, 1], X[:, 2] - mid[lt, 2]); R = mx(r); edge = np.bincount(lt, r > 0.85 * R[lt], k) / np.bincount(lt, minlength=k); wd = hi - lo
    disc = (R > 0.24) & (np.abs(wd[:, 1] - wd[:, 2]) < 0.12) & (edge > 0.45) & (np.bincount(l, minlength=k) >= 24); ax = np.minimum(np.abs(lo[:, 0]), np.abs(hi[:, 0])); bx = np.maximum(np.abs(lo[:, 0]), np.abs(hi[:, 0]))
    for lim in (0.6, 0.8):
        ok = (mx(d) < lim) & (ax > xi - 0.25) & (bx < xo + 0.25) & (lo[:, 0] * hi[:, 0] > 0) & ~disc; f = ok[l]; Y = P[ix][f]; c = Y.mean(1) if len(Y) else np.zeros((1, 3)); full = all((c[:, 0] * sd > 0).any() and np.ptp(c[c[:, 0] * sd > 0, 2]) > 0.8 * np.ptp(C[:, 0]) and np.ptp(c[c[:, 0] * sd > 0, 1]) > 0.75 * np.ptp(C[:, 1]) for sd in (1, -1))
        if full: break
    if not full: log("履带和车身粘在一起，拆不出来"); return G
    b = next(q for q in G if q["g"] == "Body" and not q["flat"]); G = G + [dict(b, id=len(G), trk=True, src=["Trk"], own=False, meta={}, k=None)]; g[ix[f]] = len(G) - 1; log(f"履带从车身上拆出来：{ok.sum()} 件 {f.sum()} 面"); return G

def unfuse(key, info, G, P, g, log):
    """车轮和车身粘在一块的（T-90M、豹 2A7V、M1A1、99 以外的好些）：绕横轴转一圈都差不多圆的件认成轮子，整件都落在轮子圆筒里的小件（螺栓、轮毂）归它；
    拆成一组组 W01…，在游戏里才转得起来。返回 { 组名: { c 中心, r 半径 } }"""
    t = loops().get(key); C = looppath(t) if t else None; ix = np.where(np.isin(g, [q["id"] for q in G if q["g"] == "Body" and not q["trk"] and not q["flat"] and q["k"] is None and not q["own"]]))[0]
    if not len(ix): return G, {}
    _, i = np.unique(np.round(P[ix].reshape(-1, 3) / 0.002).astype(np.int64), axis=0, return_inverse=True); l, k = cc(i.reshape(-1, 3)); X = P[ix].reshape(-1, 3); lt = np.repeat(l, 3); ext = lambda v, s: (lambda o: (np.maximum.at(o, lt, v * s), o * s)[1])(np.full(k, -1e9)); hi = np.stack([ext(X[:, j], 1) for j in range(3)], 1); lo = np.stack([ext(X[:, j], -1) for j in range(3)], 1); mid, wd = (lo + hi) / 2, hi - lo; r = np.hypot(X[:, 1] - mid[lt, 1], X[:, 2] - mid[lt, 2]); R = np.zeros(k); np.maximum.at(R, lt, r)
    a = np.arctan2(X[:, 1] - mid[lt, 1], X[:, 2] - mid[lt, 2]); sec = ((a + np.pi) / (2 * np.pi) * 16).astype(int) % 16; m = r > 0.86 * R[lt]; S = np.zeros((k, 16), bool); S[lt[m], sec[m]] = True; half = np.abs(P[..., 0]).max(); top = (C[:, 1].max() if C is not None else 3.6) + 0.15; xs = (loopnum(t, "bxi") or loopnum(t, "xi")) if t else half * 0.45
    seed = (np.abs(wd[:, 1] - wd[:, 2]) < 0.07 * np.maximum(wd[:, 1], wd[:, 2]) + 0.02) & (R > 0.30) & (R < 2.2) & (S.sum(1) >= 12) & (wd[:, 0] < 2.6 * R) & (np.abs(mid[:, 0]) > xs - 0.6) & (mid[:, 1] + R < top + 0.3) & (lo[:, 0] * hi[:, 0] > 0); W = []
    for c in np.where(seed)[0][np.argsort(-R[seed])]:
        for w in W:
            if (mid[c, 0] > 0) == (w["x"] > 0) and np.hypot(mid[c, 1] - w["y"], mid[c, 2] - w["z"]) < 0.16: w["lo"] = min(w["lo"], lo[c, 0]); w["hi"] = max(w["hi"], hi[c, 0]); break
        else: W.append(dict(x=mid[c, 0], y=mid[c, 1], z=mid[c, 2], R=R[c], lo=lo[c, 0], hi=hi[c, 0]))
    for w in list(W):      # 只认出一边的：另一边照着补
        if w["R"] > 0.6 and not any((q["x"] > 0) != (w["x"] > 0) and np.hypot(q["y"] - w["y"], q["z"] - w["z"]) < 0.62 for q in W): W.append(dict(w, x=-w["x"], lo=-w["hi"], hi=-w["lo"]))
    n = [sum(1 for w in W if (w["x"] > 0) == sd and w["R"] > 0.6) for sd in (False, True)]
    if min(n) < 2 or abs(n[0] - n[1]) > 1: log(f"车轮认不准（左 {n[0]} 右 {n[1]}），不拆"); return G, {}
    own = np.full(k, -1); bd = np.full(k, 9.)
    for j, w in enumerate(W): d = np.zeros(k); np.maximum.at(d, lt, np.hypot(X[:, 1] - w["y"], X[:, 2] - w["z"])); ok = (d <= w["R"] * 1.03 + 0.01) & (lo[:, 0] >= w["lo"] - 0.12) & (hi[:, 0] <= w["hi"] + 0.12); q = np.hypot(mid[:, 1] - w["y"], mid[:, 2] - w["z"]); b = ok & (q < bd); own[b] = j; bd[b] = q[b]
    out = {}; body = next(q for q in G if q["g"] == "Body" and not q["flat"])
    for j in sorted(range(len(W)), key=lambda j: (W[j]["x"] > 0, W[j]["z"])):
        f = own[l] == j
        if f.sum() < 8: continue
        w = W[j]; nm = f"W{len(out) + 1:02d}"; v = P[ix[f]].reshape(-1, 3); G = G + [dict(body, id=len(G), g=nm, trk=False, src=[nm], own=False, meta={}, k=None)]; g[ix[f]] = len(G) - 1; out[nm] = dict(c=[round(float(x), 4) for x in ((v[:, 0].min() + v[:, 0].max()) / 2, w["y"], w["z"])], r=round(float(w["R"]), 4))
    log(f"车轮从车身上拆出来：{len(out)} 个（左 {n[0]} 右 {n[1]} 个大的），{sum((own[l] == j).sum() for j in range(len(W)))} 面"); return G, out

# ---------------------------------------------------------------- 2 看得见的
def body(kind, info, q):
    g = q["g"]
    if kind == "veh": return "turret" if re.match(r"^(Turret|Rws$)", g) else "hull" if g in ("Body", "Rws") or re.match(r"^W\d", g) and False else g
    return "body" if re.match(r"^(Body|Fold|Tip|Pit)", g) else g
def visible(kind, info, G, P, g, n, A, rng, log):
    B = np.array([body(kind, info, q) for q in G], object)[g]; era = np.array([q["k"] in ("era", "erag") for q in G])[g]; clear = np.array([q["a"] is not None for q in G])[g]; whl = np.array([bool(re.match(r"^W\d", q["g"])) for q in G])[g]; vis = np.zeros(len(P), bool)
    ns = np.clip(np.ceil(A / 0.10), 2, 40).astype(int); si = np.repeat(np.arange(len(P)), ns); r1, r2 = np.sqrt(rng.random(len(si))), rng.random(len(si)); f = np.concatenate([[0], np.cumsum(ns)[:-1]]); r1[f] = 2 / 3; r2[f] = 0.5; bc = np.stack([1 - r1, r1 * (1 - r2), r1 * r2], 1)[..., None]
    for b in sorted(set(B)):
        for e in ((False, True) if b in ("hull", "turret") and (era & (B == b)).any() else (None,)):      # 爆反底下的车体：炸掉以后露出来，不算被它挡住
            tgt = (B == b) if e is None else (B == b) & (era == e); occ = (B == b) & ~clear | (whl if b == "hull" else False)
            if e is False: occ = occ & ~era
            if e: occ = occ & ~np.array([q["k"] == "era" for q in G])[g] if (np.array([q["k"] == "erag" for q in G])[g] & tgt).any() else occ
            k = np.where(tgt[si])[0]; R = Rays(P[occ])
            for j in range(0, len(k), 50000):
                z = k[j:j + 50000]; t = si[z]; o = (P[t] * bc[z]).sum(1) + n[t] * 0.012; m = 20; fr = R.free(np.repeat(o, m, 0), cosdirs(n[t], m, rng).reshape(-1, 3), 90.0).reshape(-1, m).any(1); vis[t[fr]] = True
    raw = vis.mean(); vis |= clear; q = np.round(P.reshape(-1, 3) / 0.002).astype(np.int64); _, i = np.unique(np.concatenate([q, np.repeat(g, 3)[:, None]], 1), axis=0, return_inverse=True); i = i.reshape(-1, 3); m = np.zeros(i.max() + 1, bool); m[i[vis].reshape(-1)] = True; vis = m[i].any(1) & (vis | m[i].all(1)); log(f"看得见 {raw * 100:.0f}% → 留 {vis.mean() * 100:.0f}%"); return vis

# ---------------------------------------------------------------- 3 重复件
def rigid(A, B):
    ca, cb = A.mean(0), B.mean(0); H = (A - ca).T @ (B - cb); U, S, Vt = np.linalg.svd(H); D = np.diag([1, 1, np.sign(np.linalg.det(Vt.T @ U.T)) or 1]); R = Vt.T @ D @ U.T; return R, cb - R @ ca, np.abs((A - ca) @ R.T - (B - cb)).max()
def quat(R):
    t = np.trace(R); q = np.array([1 + R[0, 0] - R[1, 1] - R[2, 2], 1 - R[0, 0] + R[1, 1] - R[2, 2], 1 - R[0, 0] - R[1, 1] + R[2, 2], 1 + t]); i = int(q.argmax()); s = 2 * np.sqrt(max(q[i], 1e-12)); a, b, c = R[2, 1] - R[1, 2], R[0, 2] - R[2, 0], R[1, 0] - R[0, 1]; d, e, f = R[0, 1] + R[1, 0], R[0, 2] + R[2, 0], R[1, 2] + R[2, 1]
    v = [(s * s / 4, d, e, a), (d, s * s / 4, f, b), (e, f, s * s / 4, c), (a, b, c, s * s / 4)][i]; v = np.array(v) / s; return v * (1 if v[3] >= 0 else -1) / np.linalg.norm(v)
def rotm(q): x, y, z, w = q; return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])
def repeats(P, UV, g, vis, skip, log, least=6):
    """相连的小件里一模一样的（贴图坐标也一样）：→ 每件的面、属于哪一类、怎么从正主转过去"""
    q = np.round(P.reshape(-1, 3) / 0.0008).astype(np.int64); _, i = np.unique(np.concatenate([q, np.repeat(g, 3)[:, None]], 1), axis=0, return_inverse=True); l, k = cc(i.reshape(-1, 3)); o = np.argsort(l, kind="stable"); st = np.r_[0, np.where(np.diff(l[o]))[0] + 1, len(o)]; fam = {}; C = []
    for a in range(k):
        j = o[st[a]:st[a + 1]]
        if len(j) < least or skip[j[0]]: continue
        kk = (len(j), *np.round(UV[j[0]].reshape(-1) * 2048).astype(int))
        for c in fam.get(kk, []):
            if np.abs(UV[c["j"]] - UV[j]).max() < 2e-4:
                R, t, e = rigid(P[c["j"]].reshape(-1, 3), P[j].reshape(-1, 3))
                if e < 0.012: c["to"].append((j, R, t)); break
        else: c = dict(j=j, to=[]); fam.setdefault(kk, []).append(c); C.append(c)
    C = [c for c in C if c["to"]]
    for c in C:
        v = vis[c["j"]].copy()
        for j, _, _ in c["to"]: v |= vis[j]
        vis[c["j"]] = v
        for j, _, _ in c["to"]: vis[j] = v
    log(f"重复件 {len(C)} 种 {sum(len(c['to']) for c in C)} 个，省 {sum(len(c['to']) * len(c['j']) for c in C)} 面"); return C
def wheels(G, P, g, vis, log):
    """一样的车轮只存一个；另一边的转半圈用"""
    out = {}; ref = []; W = {}
    for q in G:
        if re.match(r"^W\d+$", q["g"]) and not q["flat"]: W.setdefault(q["g"], []).append(q["id"])
    for w in sorted(W):
        m = np.isin(g, W[w]) & vis; v = P[m].reshape(-1, 3)
        if not len(v): continue
        c = (v.min(0) + v.max(0)) / 2; q = v - c; sd = 1 if c[0] >= 0 else -1; h = np.histogram2d(q[:, 0] * sd, np.hypot(q[:, 1], q[:, 2]), bins=(10, 10), range=((-1.6, 1.6), (0, 2.4)))[0] / len(v); sz = np.ptp(v, axis=0)
        for r in ref:
            if np.abs(r[1] - h).sum() < 0.16 and np.abs(r[2] - sz).max() < 0.06 and len(W[r[0]]) == len(W[w]): out[w] = (r[0], sd != r[3], c); break
        else: ref.append((w, h, sz, sd))
    if W: log(f"车轮 {len(W)} 个，{len(ref)} 种")
    return out

# ---------------------------------------------------------------- 4 减面
import meshoptimizer as mo
_sf = mo.simplifier.lib.meshopt_simplifyWithAttributes; _sf.restype = c_size_t; _sf.argtypes = [POINTER(c_uint), POINTER(c_uint), c_size_t, POINTER(c_float), c_size_t, c_size_t, POINTER(c_float), c_size_t, POINTER(c_float), c_size_t, POINTER(c_ubyte), c_size_t, c_float, c_uint, POINTER(c_float)]
def simplify(P, N, UV, err, wn=0.1):
    """面 → 面（位置、法线、贴图坐标都从原来的角里挑，不造新点）"""
    if len(P) < 4: return P, N, UV
    X = np.concatenate([np.round(P.reshape(-1, 3) / 5e-4), np.round(N.reshape(-1, 3) * 60), np.round(UV.reshape(-1, 2) * 8192)], 1).astype(np.int64); _, fi, iv = np.unique(X, axis=0, return_index=True, return_inverse=True); I = np.ascontiguousarray(iv.reshape(-1), np.uint32); V = np.ascontiguousarray(np.round(P.reshape(-1, 3)[fi] / 5e-4) * 5e-4, np.float32); A = np.ascontiguousarray(N.reshape(-1, 3)[fi], np.float32); w = np.full(3, wn, np.float32); D = np.empty_like(I); L = np.zeros(len(V), np.uint8); e = c_float(0); q = lambda a, t: a.ctypes.data_as(POINTER(t))
    k = _sf(q(D, c_uint), q(I, c_uint), len(I), q(V, c_float), len(V), 12, q(A, c_float), 12, q(w, c_float), 3, q(L, c_ubyte), 0, float(err), mo.SIMPLIFY_ERROR_ABSOLUTE, byref(e)); F = fi[D[:k]]; return P.reshape(-1, 3)[F].reshape(-1, 3, 3), N.reshape(-1, 3)[F].reshape(-1, 3, 3), UV.reshape(-1, 2)[F].reshape(-1, 3, 2)

# ---------------------------------------------------------------- 会转的履带：从贴地那一段剪一节（一两块履带板）当模板，Tracks.lua 照轮廓一节节摆
def clip(P, N, T, ax, v, less):
    """按平面剪三角形（留 ax 坐标 ≤ v 或 ≥ v 的一边）"""
    d = (P[..., ax] - v) * (1 if less else -1); inn = d <= 1e-9; k = inn.all(1); m = inn.any(1) & ~k; out = [(P[k], N[k], T[k])]; A = [[], [], []]
    for i in np.where(m)[0]:
        q = [[], [], []]
        for a in range(3):
            b = (a + 1) % 3
            if inn[i, a]: [q[j].append(X[i, a]) for j, X in enumerate((P, N, T))]
            if inn[i, a] != inn[i, b]: u = d[i, a] / (d[i, a] - d[i, b]); [q[j].append(X[i, a] + (X[i, b] - X[i, a]) * u) for j, X in enumerate((P, N, T))]
        for a in range(1, len(q[0]) - 1): [A[j].append([q[j][0], q[j][a], q[j][a + 1]]) for j in range(3)]
    if A[0]: out.append(tuple(np.array(x) for x in A))
    return tuple(np.concatenate([o[j] for o in out]) for j in range(3))
def link(key, G, g, P, N, UV, log):
    t = loops().get(key)
    if not t: return None
    xi, xo = loopnum(t, "bxi") or loopnum(t, "xi"), loopnum(t, "bxo") or loopnum(t, "xo"); xi = max(xi, 0.8); own = any(q["trk"] for q in G); sel = np.isin(g, [q["id"] for q in G if (q["trk"] if own else q["g"] == "Body" and q["k"] is None and not q["flat"]) and not q["flat"]]); c = P.mean(1)
    if not own: sel &= P[..., 1].max(1) < 1.2
    B = [X[sel & (P[..., 0].min(1) > xi - 0.35) & (P[..., 0].max(1) < xo + 0.35) & (P[..., 1].min(1) < 1.0)] for X in (P, N, UV)]
    if len(B[0]) < 2: return None
    y0 = B[0][..., 1].min(); top = y0 + (0.95 if own else 0.30); B = clip(*B, 1, top, True); z = B[0].reshape(-1, 3); z = z[(z[:, 1] < y0 + 0.4) & (np.abs(z[:, 2]) < 4.5), 2]; h = np.histogram(z, np.arange(-4.5, 4.51, 0.01))[0].astype(float); h -= h.mean(); f = np.convolve(h, np.ones(3) / 3, "same"); a = np.correlate(f, f, "full")[len(f) - 1:]; pit = 0.0
    if a[0] > 0 and len(z) > 300:
        a /= a[0]; pk = [i for i in range(24, 200) if a[i] > a[i - 1] and a[i] >= a[i + 1] and a[i] > 0.5]
        if pk: b = max(a[i] for i in pk); pit = next(i for i in pk if a[i] > 0.8 * b) * 0.01
    L = pit * max(1, round(0.9 / pit)) if pit else 0.95; best = None
    for s0 in np.arange(-1.4, -1.4 + max(pit, 0.3), 0.02):      # 从板缝剪：剪断的面最少
        n = sum(((B[0][..., 2].min(1) < v) & (B[0][..., 2].max(1) > v)).sum() for v in (s0, s0 + L))
        if best is None or n < best[0]: best = (n, s0)
    s0 = best[1]; Q = clip(*clip(*B, 2, s0, False), 2, s0 + L, True); n = np.cross(Q[0][:, 1] - Q[0][:, 0], Q[0][:, 2] - Q[0][:, 0]); k = np.linalg.norm(n, axis=1) > 1e-6; Q = tuple(x[k] for x in Q)
    if len(Q[0]) < 2: return None
    # 每种朝向都有才算剪到了东西；太碎的减一减
    Q = simplify(*Q, 0.010); log(f"履带一节：板距 {pit:.2f}，一节 {L:.2f} 格，{len(Q[0])} 面，剪断 {best[0]}"); return dict(P=Q[0], N=Q[1], T=Q[2], L=float(L), y0=float(y0), z=float(s0 + L / 2), x=(xi + xo) / 2)

# ---------------------------------------------------------------- 5 贴图重排
def islands(UV, size=4096):
    """每个面属于图集上的哪一片（同一块像素 = 同一片：共用贴图的车轮、履带板自动归到一起）"""
    m = np.zeros((size, size), np.uint8); q = UV * size
    for t in np.floor(q).astype(np.int32): cv2.fillConvexPoly(m, t, 1)
    n, L = cv2.connectedComponents(m, connectivity=8, ltype=cv2.CV_32S); c = np.clip(np.floor(q[:, 0]).astype(int), 0, size - 1); return L[c[:, 1], c[:, 0]], n
def repack(UV, grp, K, log, pad=1):
    """grp 每个面属于哪一堆（一堆尽量进同一张图）→ 每个面在第几张图、新坐标、每片的搬法"""
    I, n = islands(UV); q = UV * 4096; lo = np.full((n, 2), 1e9); hi = -lo; np.minimum.at(lo, I, q.min(1)); np.maximum.at(hi, I, q.max(1)); u = np.unique(I); gi = np.zeros(n, int); gi[I[::-1]] = grp[::-1]; lo, hi, gi = lo[u], hi[u], gi[u]; wh = hi - lo; a = wh.prod(1) + 1; r = np.searchsorted(u, I)
    # 一堆一堆按次序排成一长条，切成面积差不多的 K 段；切在堆里就把那一堆分到两张图
    order = np.lexsort((-wh[:, 1], gi)); area = np.array([a[gi == x].sum() for x in range(grp.max() + 1)]); tot = area.sum(); at = np.zeros(len(u), int); cum = 0.0; b = 0
    for x in range(len(area)):
        ix = np.where(gi == x)[0]
        if not len(ix): continue
        ix = ix[np.argsort(-a[ix])]; room = (b + 1) * tot / K - cum
        if area[x] <= room * 1.12 or b == K - 1: at[ix] = b; cum += area[x]
        else:
            for i in ix:      # 大的先放，满了往下一张
                if cum + a[i] / 2 > (b + 1) * tot / K and b < K - 1: b += 1
                at[i] = b; cum += a[i]
        while b < K - 1 and cum >= (b + 1) * tot / K - tot / K * 0.06: b += 1
    P = np.zeros((len(u), 2), int); Q = P.copy(); sc = np.ones(len(u)); used = []
    for k in range(K):      # 每张图各自放到最大
        ix = np.where(at == k)[0]
        if not len(ix): used.append((0, 0)); continue
        def fit(s):
            q_ = np.ceil(wh[ix] * s).astype(int) + 1 + 2 * pad
            if q_.max() > N1: return None
            o = np.lexsort((-q_[:, 0], -q_[:, 1])); ok, p = _skyline(q_[o], N1, N1); r_ = np.empty_like(p); r_[o] = p; return (r_, q_) if ok else None
        l, h = 0.03, 1.0; best = None
        for _ in range(16):
            m = (l * h) ** 0.5; f = fit(m)
            if f: l = m; best = (m, *f)
            else: h = m
            if h / l < 1.004: break
        sc[ix], P[ix], Q[ix] = best; used.append((best[0], best[2].prod(1).sum() / N1 ** 2))
    off = P + pad + 0.5 - lo * sc[:, None]; new = (q * sc[r][:, None, None] + off[r][:, None]) / N1; log(f"{len(u)} 片，每张：" + "，".join(f"缩到 {a:.3f} 用掉 {100 * b:.0f}%" for a, b in used)); return at[r], new, dict(s=sc, off=off, at=at, P=P, Q=Q, r=r)
def pull(im, m):
    """空白处用周围颜色由粗到细填平（好压，缩小也不渗出别的颜色）"""
    im = im.astype(np.float32); m = m.astype(np.float32); im = im if im.ndim == 3 else im[..., None]; L = [(im * m[..., None], m)]
    while min(L[-1][1].shape) > 1: a, b = L[-1]; h, w = b.shape; L.append((a.reshape(h // 2, 2, w // 2, 2, -1).sum((1, 3)), b.reshape(h // 2, 2, w // 2, 2).sum((1, 3))))
    v = L[-1][0] / np.maximum(L[-1][1], 1e-6)[..., None]
    for a, b in L[-2::-1]:
        v = cv2.resize(v, (b.shape[1], b.shape[0]), interpolation=cv2.INTER_LINEAR); v = v if v.ndim == 3 else v[..., None]; k = np.minimum(b, 1)[..., None]; v = v * (1 - k) + a / np.maximum(b, 1e-6)[..., None] * k
    return v
def maps(d, UVs, at, new, R, K):
    """→ 每张图：颜色 1024、法线 1024、粗糙度 512、金属度 256（取样前先两倍大，再缩一半）"""
    from filmtex import _raster
    M = {x: cv2.imread(f"{d}/{x}.jpg", 1 if x in "cn" else 0) for x in "cnrm"}; M = {k: (v[..., ::-1] if v.ndim == 3 else v) for k, v in M.items()}; out = []; S = 2 * N1
    for k in range(K):
        X = np.full((S, S), -1, np.float32); Y = X.copy(); C = np.zeros((S, S), bool); ii = np.where(R["at"] == k)[0]
        for i in ii:
            (x, y), (w, h) = R["P"][i], R["Q"][i]; gx, gy = np.meshgrid((np.arange(2 * x, 2 * (x + w)) + 0.5) / 2, (np.arange(2 * y, 2 * (y + h)) + 0.5) / 2); X[2 * y:2 * (y + h), 2 * x:2 * (x + w)] = (gx - R["off"][i, 0]) / R["s"][i]; Y[2 * y:2 * (y + h), 2 * x:2 * (x + w)] = (gy - R["off"][i, 1]) / R["s"][i]
        f = at == k; I, _ = _raster((new[f] * S).astype(np.float64), S, S, np.arange(f.sum(), dtype=np.int32)); C = I >= 0; C1 = C.reshape(N1, 2, N1, 2).mean((1, 3)); o = {}
        for x, im in M.items():
            r = im.shape[0] / 4096; lod = max(1, round(1 / R["s"][ii[0]] * r / 2)) if len(ii) else 1; 
            if lod > 1: im = cv2.resize(im, None, fx=1 / lod, fy=1 / lod, interpolation=cv2.INTER_AREA); r /= lod
            v = cv2.remap(im, X * r - 0.5, Y * r - 0.5, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE).astype(np.float32); v = v if v.ndim == 3 else v[..., None]; v = (v * C[..., None]).reshape(N1, 2, N1, 2, -1).sum((1, 3)) / np.maximum(C.reshape(N1, 2, N1, 2).sum((1, 3)), 1)[..., None]; o[x] = pull(v, C1 > 0)
        q = o["n"] / 127.5 - 1; q /= np.linalg.norm(q, axis=-1, keepdims=True) + 1e-6; o["n"] = (q[..., :2] + 1) * 127.5; o["r"] = cv2.resize(o["r"], (512, 512), interpolation=cv2.INTER_AREA); o["m"] = cv2.resize(o["m"], (256, 256), interpolation=cv2.INTER_AREA); o["cover"] = C1; out.append(o)
    return out

def contact(det, P, N, UV, at, im, log, far=0.62, m=14):
    """零件底下、旁边的暗影：每个像素往外打短射线，被零件挡住多少就暗多少（贴图是现成的，不重烘）"""
    from filmtex import _raster
    T = det.tri()[0] * 2.8; R = Rays(T); rng = np.random.default_rng(7); from scipy.spatial import cKDTree
    kd = cKDTree(np.concatenate([T.reshape(-1, 3), T.mean(1)])[::2]); tot = 0
    for k, o in enumerate(im):
        f = at == k; I, Bc = _raster((UV[f] * N1).astype(np.float64), N1, N1, np.arange(f.sum(), dtype=np.int32)); M = I >= 0; t = I[M]; b = Bc[M]; w = np.stack([1 - b[:, 0] - b[:, 1], b[:, 0], b[:, 1]], 1)[..., None]; p = (P[f][t] * w).sum(1); n = (N[f][t] * w).sum(1); n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-9; near = np.where(kd.query(p, distance_upper_bound=far)[0] < far)[0]; oc = np.zeros(len(p), np.float32)
        for j in range(0, len(near), 60000): z = near[j:j + 60000]; d = cosdirs(n[z], m, rng); oc[z] = 1 - R.free(np.repeat(p[z] + n[z] * 0.012, m, 0), d.reshape(-1, 3), far).reshape(-1, m).mean(1)
        A = np.zeros((N1, N1), np.float32); A[M] = oc; W = M.astype(np.float32); g = cv2.GaussianBlur(A, (0, 0), 0.8) / np.maximum(cv2.GaussianBlur(W, (0, 0), 0.8), 1e-3); g[~M] = 0; o["c"] = o["c"] * (1 - 0.72 * np.clip(g, 0, 1))[..., None] ** 0.55; tot += (oc > 0.05).sum()
    log(f"零件的暗影：{tot} 个像素")

# ---------------------------------------------------------------- 一辆
def flat3(a): return [round(float(x), 4) for x in a]
def make(kind, key, K=None, log=print, qc=62, qn=45):
    t0 = time.time(); rng = np.random.default_rng(3); info, G, P, N, UV, g, n, A = gather(kind, key, log); vis = visible(kind, info, G, P, g, n, A, rng, log) if key not in ("aft", "tvc") else np.ones(len(P), bool); full = len(P)      # 喷口的调节片会开合：都留着
    # 整组的爆反不存：和一块块的砖是同一批面
    ek = {q["id"]: q for q in G if q["k"] == "era"}; eg_ = {q["id"]: q for q in G if q["k"] == "erag"}; tie = {i: [j for j, b in ek.items() if b["eg"] == q["eg"]] for i, q in eg_.items()}; cnt = np.bincount(g, minlength=len(G))
    for i, js in list(tie.items()):
        if not js or abs(sum(cnt[j] for j in js) - cnt[i]) > 0.02 * cnt[i] + 4 or len({G[j]["flat"] for j in js + [i]}) > 1: log(f"  爆反组 {G[i]['src'][0]}：砖 {sum(cnt[j] for j in js)} 面、整组 {cnt[i]} 面，对不上，单独存"); del tie[i]
    drop = np.isin(g, list(tie)); 
    for i, js in tie.items():      # 砖看得见的面 = 整组里看得见的（砖单独算时侧面全露着，留着：旁边那块炸掉就看见了）
        pass
    vis &= ~drop
    wh = wheels(G, P, g, vis, log) if kind == "veh" else {}; vis &= ~np.isin(g, [q["id"] for q in G if q["g"] in wh and not q["flat"]]); flat = np.array([q["flat"] for q in G])[g]
    C = repeats(P, UV, g, vis, flat | drop | ~np.isin(g, np.unique(g[vis])), log)
    # 切成一段段：每组自己的 + 每种重复件
    sg = np.full(len(P), -1); segs = [q["id"] for q in G]; ins = {i: [] for i in range(len(G))}
    sg[vis] = g[vis]
    for c in C:
        s = len(segs); segs.append(-1); sg[c["j"][vis[c["j"]]]] = s; ins[g[c["j"][0]]].append((s, np.eye(3), np.zeros(3)))
        for j, R, t in c["to"]: sg[j] = -1; ins[g[j[0]]].append((s, R, t))
    S0 = {s: np.where(sg == s)[0] for s in range(len(segs))}; S0 = {s: k for s, k in S0.items() if len(k)}
    for err in (0.008, 0.012, 0.018, 0.026, 0.036):      # 先按 3 毫米；还多于九万面的再放宽一点（最多 1.3 厘米）
        S = {s: simplify(P[k], N[k], UV[k], err) for s, k in S0.items()}
        if sum(len(x[0]) for x in S.values()) <= 90000: break
    ids = sorted(S); n0 = sum((sg == s).sum() for s in ids); Q = [np.concatenate([S[s][i] for s in ids]) for i in range(3)]; lab = np.concatenate([np.full(len(S[s][0]), s) for s in ids]); log(f"{full} 面 → 不重复 {n0} → 减面 {len(lab)}（{err / 2.8 * 1000:.0f} 毫米），{time.time() - t0:.1f}s")
    lk = link(key, G, g, P, N, UV, log) if kind == "veh" else None      # 履带的一节：单独一段
    if lk: s = len(segs); segs.append(-1); S[s] = (lk["P"], lk["N"], lk["T"]); lk["s"] = s; ids = sorted(S); Q = [np.concatenate([S[x][i] for x in ids]) for i in range(3)]; lab = np.concatenate([np.full(len(S[x][0]), x) for x in ids]); tq = next((q for q in G if q["trk"]), None) or next(q for q in G if q["g"] == "Body" and not q["flat"])
    # 重复件归到用它的那一组里排图
    home = {i: i for i in range(len(G))}
    if lk: home[lk["s"]] = tq["id"]
    for i, l in ins.items():
        for s, _, _ in l: home.setdefault(s, i)
    def heap(q): return 3 if q["k"] in ("era", "erag") else 2 if q["trk"] or re.match(r"^W\d", q["g"]) else 0 if q["g"] == "Body" else 1
    H = np.array([heap(G[home[s]]) for s in lab]); tx = ~np.array([G[home[s]]["flat"] for s in lab]); used = sorted(set(H[tx])); H = np.searchsorted(used, H).clip(0, len(used) - 1); e1, e2 = Q[2][tx][:, 1] - Q[2][tx][:, 0], Q[2][tx][:, 2] - Q[2][tx][:, 0]; area = float(np.abs(e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0]).sum() / 2)
    if K is None: K = 3 if area > 0.30 else 2
    at = np.full(len(lab), -1); new = np.zeros_like(Q[2]); im = []
    if tx.any(): at[tx], new[tx], R = repack(Q[2][tx], H[tx], K, log); im = maps(f"{SRC}/{kind}_{key}", None, at[tx], new[tx], R, K)
    det = None
    if kind == "veh":      # 细节：摆法照 vehdet_cars.py；零件在车身上压出来的一圈暗影画进贴图
        import vehdet; vehdet.FT = SRC; det = vehdet.load(key, True, log); [log("  !", x) for x in det.warn]; det = det if det.items or det.lines else None
        if det and tx.any(): contact(det, Q[0][tx], Q[1][tx], new[tx], at[tx], im, log)
    # 每段按图分开（同一段用两张图的拆两份），排好顺序，压
    pcs = {}; F = []; f0 = 0
    for s in ids:
        for k in sorted(set(at[lab == s])):
            z = np.where((lab == s) & (at == k))[0]; g3 = np.round(Q[0][z] / STEP).astype(np.int64); X = np.concatenate([g3.reshape(-1, 3), np.round(new[z].reshape(-1, 2) / UVQ).astype(np.int64)], 1); _, i = np.unique(X, axis=0, return_inverse=True); L, _ = cc(i.reshape(-1, 3)); z = z[mp.arrange(g3, L)]; F.append(z); pcs.setdefault(s, {})[int(k)] = [f0, len(z)]; f0 += len(z)
    F = np.concatenate(F); mesh = mp.enc(Q[0][F], Q[1][F], new[F], STEP, UVQ)
    # 拼法
    lst = []; parts = []; nt = 0
    def emit(name, q, k, rng_, li):
        nonlocal nt
        v = [Q[0][F[a:a + b]].reshape(-1, 3) for a, b in rng_] + [Q[0][F[a:a + b]].reshape(-1, 3) @ np.asarray(R_).T + t for (a, b), R_, t in li]; v = np.concatenate(v); lo, hi = v.min(0), v.max(0); i0 = len(lst); tri = sum(b for _, b in rng_) + sum(r[1] for r, _, _ in li); assert tri <= 20000, (name, tri); nt += tri
        for r, R_, t in li: lst.append((r, R_, t))
        e = dict(n=name, g=q["g"], c=flat3((lo + hi) / 2), s=flat3(np.maximum(hi - lo, 0.02)), f=rng_, t=int(tri)); e.update({"i": [i0, len(li)]} if li else {}); e.update({"at": k, "col": q["col"]} if k >= 0 else {"col": q["col"]}); e.update({"a": round(q["a"], 2)} if q["a"] is not None else {}); e.update({"p": q["meta"]} if q["meta"] else {}); e.update({"trk": 1} if q["trk"] else {}); parts.append(e)
    for q in G:
        i = q["id"]
        if q["g"] in wh and not q["flat"]: continue
        own = {}; 
        for j in tie.get(i, [i]):
            for k, r in pcs.get(j, {}).items(): own.setdefault(k, ([], []))[0].append(r)
            for s, R_, t in ins.get(j, []):
                for k, r in pcs.get(s, {}).items(): own.setdefault(k, ([], []))[1].append((r, R_, t))
        base = q["src"][0] if q["own"] or q["k"] == "erag" else re.sub(r"\W", "", q["g"]) + ("Trk" if q["trk"] else ""); m = 0
        for k, (r, li) in sorted(own.items()):
            todo = [("f", x) for x in r] + [("i", x) for x in li]; cur = ([], []); c = 0
            def flush():
                nonlocal cur, c, m
                if c: m += 1; emit(base if (q["own"] or q["k"] == "erag") and m == 1 else f"{base}_a{len(parts) + 1}", q, k, *cur); cur = ([], []); c = 0
            for w, x in todo:
                if w == "f":
                    a, b = x
                    while b:
                        h = min(b, 19900 - c)
                        if h < min(b, 400): flush(); continue
                        cur[0].append([a, h]); c += h; a += h; b -= h
                        if c >= 19900: flush()
                else:
                    if c + x[0][1] > 19900: flush()
                    cur[1].append(x); c += x[0][1]
            flush()
    if lk:
        r = pcs[lk["s"]]; k0 = max(r, key=lambda k: r[k][1])
        for k, x in sorted(r.items()): emit("Link" if k == k0 else f"Link_{k}", dict(tq, g="Link", meta={}, trk=False, a=None), k, [x], [])
    # 摆法：段 [起面, 面数]、四元数前三个（w ≥ 0）、平移
    I = np.zeros((len(lst), 5), np.int64); T3 = np.zeros((len(lst), 3))
    for a, (r, R_, t) in enumerate(lst): v = quat(np.asarray(R_)); I[a] = [r[0], r[1], *np.round(v[:3] * 32767)]; T3[a] = t
    ib = b"".join([I[:, 0].astype("<u4").tobytes(), I[:, 1].astype("<u2").tobytes()] + [I[:, c].astype("<i2").tobytes() for c in (2, 3, 4)] + [T3[:, c].astype("<f4").tobytes() for c in range(3)]) if lst else b""
    blob = []; off = 0
    def put(b): nonlocal off; blob.append(b); off += len(b); return [off - len(b), len(b)]
    J = dict(v=1, kind=kind, key=key, mesh=put(ic.pack(mesh)), ni=len(lst), parts=parts, tris=nt)
    if lk: J["link"] = dict(L=round(lk["L"], 4), y=round(lk["y0"], 4), z=round(lk["z"], 4), x=round(lk["x"], 4))
    if key in SAME: J["src"] = SAME[key][0]      # 换涂装借的谁的外形
    if ib: J["inst"] = put(ic.pack(ib))
    if det: b_, d_ = vehdet.pack(det); J["det"] = dict(d_, b=put(ic.pack(b_)), n=[len(det.items), len(det.lines)])      # 细节零件：摆法表（游戏里 KitMesh.lua 照着拼）
    if info.get("art_las"): J["las"] = info["art_las"]
    if info.get("art_wheels"): J["wheels"] = info["art_wheels"]      # 从车身上拆出来的轮子：补进元数据，转、颠都照它
    if wh: J["wheel"] = {w: dict(r=r, **({"fl": 1} if fl else {}), c=flat3(c)) for w, (r, fl, c) in wh.items()}
    J["img"] = [dict(c=put(ic.pack(ic.rgb(o["c"], qc, qc - 10))), n=put(ic.pack(ic.raw([o["n"][..., 0], o["n"][..., 1]], [ic.table(qn)] * 2))), r=put(ic.pack(ic.raw([o["r"]], [ic.table(50)]))), m=put(ic.pack(ic.raw([o["m"]], [ic.table(50)])))) for o in im]
    j = json.dumps(J, separators=(",", ":")).encode(); b = b"VA1" + struct.pack("<I", len(j)) + j + b"".join(blob); z = lambda x: J[x][1] // 1024 if x in J else 0
    log(f"画 {nt} 面 {len(parts)} 块（存 {len(F)} 面）；共 {len(b) // 1024}K：头 {len(j) // 1024}K 网格 {z('mesh')}K 摆法 {z('inst')}K 色 {sum(o['c'][1] for o in J['img']) // 1024}K 法线 {sum(o['n'][1] for o in J['img']) // 1024}K 糙 {sum(o['r'][1] for o in J['img']) // 1024}K 金 {sum(o['m'][1] for o in J['img']) // 1024}K，{time.time() - t0:.1f}s"); return b, dict(P=Q[0][F], N=Q[1][F], T=new[F], im=im, J=J, inst=lst)
def stores(log=print):
    """机载弹（models/stores/*.glb：52 种、没有贴图，颜色材质在 StoreMeta.lua 里）→ 一个包，块名就是 X_<型号>__<块>"""
    Q = [[], [], []]; parts = []; f0 = 0
    for f in ("stores.glb", "stores_f117.glb"):
        for nm, P, N, T in read_glb(os.path.join(ROOT, "models", "stores", f)):
            if any(p["n"] == nm for p in parts): continue
            P, N, T = simplify(P, N, T * 0, 0.004); v = P.reshape(-1, 3); P = P - (v.min(0) + v.max(0)) / 2; g3 = np.round(P / STEP).astype(np.int64); X = np.unique(g3.reshape(-1, 3), axis=0, return_inverse=True)[1]; o = mp.arrange(g3, cc(X.reshape(-1, 3))[0]); v = P.reshape(-1, 3); lo, hi = v.min(0), v.max(0); parts.append(dict(n=nm, g="Body", c=flat3((lo + hi) / 2), s=flat3(np.maximum(hi - lo, 0.02)), f=[[f0, len(P)]], t=len(P))); f0 += len(P); [q.append(x[o]) for q, x in zip(Q, (P, N, T))]
    b = ic.pack(mp.enc(*[np.concatenate(q) for q in Q], 0.002, UVQ)); j = json.dumps(dict(v=1, kind="sto", key="stores", mesh=[0, len(b)], ni=0, parts=parts, img=[]), separators=(",", ":")).encode(); log(f"机载弹 {len({p['n'].split('__')[0] for p in parts})} 种 {len(parts)} 块 {f0} 面，{(len(b) + len(j)) // 1024}K"); return b"VA1" + struct.pack("<I", len(j)) + j + b
if __name__ == "__main__":
    if sys.argv[1:] == ["stores"]: b = stores(); open(f"{OUT}/sto_stores.art", "wb").write(b); sys.exit()
    o = dict(a.split("=") for a in sys.argv[1:] if "=" in a and not a.startswith("--")); os.makedirs(OUT, exist_ok=True)
    if "--list" in sys.argv: L = sorted((os.path.getsize(f"{OUT}/{f}"), f) for f in os.listdir(OUT)); [print(f"{s // 1024:6}K {f}") for s, f in L]; print(len(L), "个，共", sum(s for s, _ in L) // 1024 // 1024, "MB"); sys.exit()
    for a in [a for a in sys.argv[1:] if "=" not in a and not a.startswith("--")]:
        kind, key = a.split("/")
        try: b, _ = make(kind, key, int(o["k"]) if "k" in o else None, lambda *x: print(a, *x, flush=True)); open(f"{OUT}/{kind}_{key}.art", "wb").write(b)
        except Exception as ex: import traceback; print("!!", a, repr(ex)); traceback.print_exc()
