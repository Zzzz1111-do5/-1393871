#!/usr/bin/env python3
# Roblox全面大战场——装甲按原模型的真外形（用户「把123做掉」的 1、2：炮弹打在车的真外形上，不再是一个隐形方盒；装甲是一块块斜着的板）：
#   读 models/veh/<键>.glb（坐标就是车的底座系：原点车底中心，X 右、Y 上、−Z 朝前，单位格，同 ImportedMeta），每型算
#   ① 车体：凸多面体。履带车分上下两块——履带顶往上一块（全宽：车体侧面、翼子板、侧裙上沿），履带顶往下两条履带中间一块（下车体：首下、车底、
#      侧面下半截），这样履带上面伸出去的翼子板不会把两条履带中间那段空当连成一整块实心；轮式车一块。
#      不算：车轮、履带、负重轮、侧裙板下半截（它们是④的间隔装甲）、天线、电缆、扶手这类细杆、零碎小件、车里的内饰（Inside / Cav* / Int / Glass）、
#      车顶武器站（Rws / RwsGun）、BMPT 车头的榴弹发射器（Agl*）、雷达（Radar）；翼子板伸到车头 / 车尾外面的那截也削掉（不然首上前面会连出一块实心）
#   ② 炮塔：炮塔组 + 炮组里的炮盾（离炮膛轴线比炮管粗得多的那部分；炮管不算——炮管还是 Armor.lua 的 GunHit），放在炮塔系
#      （原点 = 炮塔转轴 = ImportedMeta 的 tur = VehDefs turret.pivot，W.toTur 就是按它转的）；伸进车体的炮塔篮截掉；
#      坐在炮塔顶上的车长塔、瞄准镜座、舱盖、遥控武器站（整块都在炮塔顶面以上）和别处凸出去把凸包撑出一大片空当的块不进炮塔那一块，
#      够大的各自一个轴对齐的小盒子（③）——不然炮塔顶会被拉成一个空心的尖顶；顶上剩的零碎按面积 97% 分位的高度封顶（车体同样封顶）
#   ③ 炮塔顶上的车长塔 / 瞄准镜座：炮塔系的小盒子（弱点：车长塔）
#   ④ 履带车两侧的履带（连侧裙板、挂在侧裙上的爆反块）：底座系的盒子，当间隔装甲（动能弹掉一点穿深，破甲弹在履带上起爆、隔着空当打车体侧面）
#   每块凸多面体最多 MAXP 个平面：先求凸包、并共面的面，再从包围盒开始一块一块加「切掉空当最多」的面（体积按撒点估）；
#   每个面标类别（正面 / 侧面 / 后面 / 顶 / 底 / 内：上下两块车体的分界面，不算装甲）和面积。
#   模型姿势和游戏里的车对不上的几型（SPEC 的 param：发射架竖着、拖车横着放）不拟合，游戏里按型号表尺寸的参数化外形（WtDamage）。
#   写 src/ReplicatedStorage/ArmorMeta.lua；打印每型：面数、多面体范围和凸包比大多少、和 VehDefs 的 W / H / L（服务器命中盒 Root）比凸出去多少——
#     车体（连履带、侧裙）超 0.3 格的记 hb（Armor.lua 照它另放一个不挡人的车体命中盒），炮塔转起来伸出 Root 的由 Armor.lua 放跟着炮塔转的炮塔命中盒（tbb）
#   用法（仓库根目录）：python3 -I tools/models/armorfit.py [键 …] [--png <目录>]（只给几个键：别的型号照旧；
#     --png：每型画三视图，灰的是模型、红线车体多面体、橙线炮塔、蓝框履带、绿框车长塔 / 镜座、灰框 Root）
import ctypes, ctypes.util, json, math, os, sys, tempfile
import numpy as np
from scipy.spatial import ConvexHull, HalfspaceIntersection
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

ROOT = os.getcwd()
HERE = os.path.join(ROOT, 'tools', 'models')
sys.path.insert(0, HERE)
import glbio   # noqa: E402

OUT = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'ArmorMeta.lua')
MAXP = 40          # 每块凸多面体最多几个平面
# 不按模型拟合、游戏里退回按型号表尺寸的参数化外形（WtDamage 的 paramShape）的：模型的姿势 / 朝向跟游戏里的车对不上
SPEC = {
    'm270': {'param': '发射箱在模型里转到侧面、举起来了（车体组里），凸包会把半边天包进去'},
    'patriot': {'param': '发射架模型里是竖起来的、四条支腿放下来了（±8 格宽），凸包大半是空的'},
    'cram': {'param': '拖车在模型里横着放（17 格宽、型号表 8 格），转台、炮罩 23 格高'},
    # M42：敞开式炮塔，炮架、摇架坐在车体的井里（比座圈低 1.7 格）。车体在转轴附近的点大半是井里的内壁，「车体顶」估低了，
    #   炮组里认成「炮盾」的那几块又伸到井里——炮塔多面体的下半截埋进车体，座圈那一圈也算到车体里面去。
    #   ycut：炮塔从这个高度（模型坐标）往上算，写车体顶 5.36 往下 0.35 格；mantcut = False：炮盾不把这条线再往下拉
    'm42': {'mantcut': False, 'ycut': 5.0},
}
SKIP_GROUPS = ('Inside', 'Int', 'Glass', 'Rws', 'RwsGun', 'Radar', 'Agl1', 'Agl2', 'Gun1', 'Gun2')


def log(*a):
    print(*a, flush=True)


# ---------------------------------------------------------------- 游戏里的型号数据（VehDefs / ImportedMeta / TechTree）：用测试台的 Lua 5.4 跑一遍读出来
LUA_DUMP = r'''
local R = dofile(MOCK_DIR .. "/rbx.lua"); dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local IM = R.require(RS:FindFirstChild("ImportedMeta"))
local TT = R.require(RS:FindFirstChild("TechTree"))
local function enc(v)
  local t = type(v)
  if t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then return "null" end
    return string.format("%.6g", v)
  elseif t == "string" then return string.format("%q", v):gsub("\\\n", "\\n")
  elseif t == "boolean" then return tostring(v)
  elseif t == "table" then
    if v._x ~= nil and v._y ~= nil and v._z ~= nil then return string.format("[%.6g,%.6g,%.6g]", v._x, v._y, v._z) end
    local n = #v
    local isArr = n > 0
    if isArr then for k in pairs(v) do if type(k) ~= "number" then isArr = false break end end end
    local out = {}
    if isArr then
      for i = 1, n do out[#out + 1] = enc(v[i]) end
      return "[" .. table.concat(out, ",") .. "]"
    end
    for k, x in pairs(v) do
      if type(k) == "string" or type(k) == "number" then
        local s = enc(x)
        if s then out[#out + 1] = string.format("%q", tostring(k)) .. ":" .. s end
      end
    end
    return "{" .. table.concat(out, ",") .. "}"
  end
  return nil
end
local veh = {}
for id, d in pairs(VD.D) do
  local T = d.turret
  veh[id] = { cat = d.cat, arch = d.arch, W = d.W, H = d.H, L = d.L, hullH = d.hullH, clear = d.clear, like = d.like,
    pivot = T and T.pivot, tsize = T and T.size, arc = T and T.arc and true or nil, gun = d.gun and d.gun.pivot, glen = d.gun and d.gun.len,
    cupola = d.cupola, rw = d.rw, model = IM.alias[id] or (d.like and IM.alias[d.like]) or nil }
end
local tree = {}
for _, nat in ipairs(TT.NATIONS) do
  for _, it in ipairs(TT.list[nat].ground) do tree[#tree + 1] = it.play end
end
local im = {}
for key, m in pairs(IM.m) do
  local wh = {}
  for k, w in pairs(m.wheels or {}) do wh[k] = { c = w.c, r = w.r } end
  im[key] = { tur = m.tur, gun = m.gun, muz = m.muz, hull = m.hull, wheels = wh }
end
local f = io.open(OUT_JSON, "w")
f:write(enc({ veh = veh, tree = tree, im = im, alias = IM.alias, old = IM.old }))
f:close()
'''


def game_data():
    mock = os.path.join(ROOT, 'tools', 'mock')
    src = os.path.join(ROOT, 'src')
    name = ctypes.util.find_library('lua5.4') or 'liblua5.4.so.0'
    lib = ctypes.CDLL(name)
    lib.luaL_newstate.restype = ctypes.c_void_p
    lib.luaL_openlibs.argtypes = [ctypes.c_void_p]
    lib.luaL_loadstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    lib.luaL_loadstring.restype = ctypes.c_int
    lib.lua_pcallk.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_ssize_t, ctypes.c_void_p]
    lib.lua_pcallk.restype = ctypes.c_int
    lib.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
    lib.lua_tolstring.restype = ctypes.c_char_p
    lib.lua_close.argtypes = [ctypes.c_void_p]
    fd, path = tempfile.mkstemp(suffix='.json')
    os.close(fd)
    L = lib.luaL_newstate()
    lib.luaL_openlibs(L)
    code = 'MOCK_DIR = [==[%s]==]\nSRC_DIR = [==[%s]==]\nOUT_JSON = [==[%s]==]\n' % (mock, src, path) + LUA_DUMP
    if lib.luaL_loadstring(L, code.encode('utf-8')) != 0 or lib.lua_pcallk(L, 0, 0, 0, 0, None) != 0:
        err = lib.lua_tolstring(L, -1, None).decode('utf-8', 'replace')
        lib.lua_close(L)
        raise SystemExit('读不了型号数据：' + err)
    lib.lua_close(L)
    data = json.load(open(path, encoding='utf-8'))
    os.unlink(path)
    return data


# ---------------------------------------------------------------- 模型：按块名分组的三角形（k × 3 × 3，格）
def group_of(node):
    return glbio.part_name(node).rsplit('_', 1)[0]


def is_wheel(g):
    return len(g) >= 2 and g[0] == 'W' and g[1:].isdigit()


def load_groups(key):
    J, BIN = glbio.read_glb(os.path.join(ROOT, 'models', 'veh', key + '.glb'))
    out = {}
    for m in glbio.meshes(J, BIN):
        g = group_of(m.node)
        if g.startswith('Cav') or g in SKIP_GROUPS:
            continue
        out.setdefault(g, []).append(m.P[m.idx])
    return {g: np.concatenate(v) for g, v in out.items()}


def tri_area(T):
    return 0.5 * np.linalg.norm(np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]), axis=1)


class Comp:
    """一个连通块（顶点按 5 毫米焊在一起）：三角形、包围盒、面积"""
    __slots__ = ('T', 'lo', 'hi', 'ext', 'area', 'kind')

    def __init__(self, T):
        self.T = T
        V = T.reshape(-1, 3)
        self.lo, self.hi = V.min(0), V.max(0)
        self.ext = self.hi - self.lo
        self.area = float(tri_area(T).sum())
        self.kind = ''


def components(T):
    if len(T) == 0:
        return []
    V = T.reshape(-1, 3)
    key = np.round(V * 200).astype(np.int64)
    _, inv = np.unique(key, axis=0, return_inverse=True)
    inv = inv.reshape(-1, 3)
    n = int(inv.max()) + 1
    a = np.concatenate([inv[:, 0], inv[:, 1]])
    b = np.concatenate([inv[:, 1], inv[:, 2]])
    G = coo_matrix((np.ones(len(a)), (a, b)), shape=(n, n))
    _, lab = connected_components(G, directed=False)
    tl = lab[inv[:, 0]]
    order = np.argsort(tl, kind='stable')
    tl = tl[order]
    cuts = np.nonzero(np.diff(tl))[0] + 1
    return [Comp(T[idx]) for idx in np.split(order, cuts)]


def junk(c):
    """零碎小件、细杆（天线、电缆、扶手、栏杆）、贴花、格栅架子（T-72B3 炮塔顶上的防无人机笼子、尾舱的筐）：不算装甲"""
    e = np.sort(c.ext)
    if e[2] < 0.3 or c.area < 0.04:
        return 'tiny'
    if e[1] < 0.18 and e[2] > 1.2:
        return 'stick'
    if e[1] < 0.3 and e[2] > 5 * max(e[1], 0.05) and c.area < 1.2:
        return 'stick'
    if e[1] < 0.36 and e[2] > 6 * e[1]:
        return 'stick'   # 天线杆（带底座的粗一点）
    if e[0] < 0.02 and c.area < 1.0:
        return 'decal'
    if e[0] < 0.08 and e[1] < 0.45 and e[2] > 5 * e[1]:
        return 'bar'   # 扁条（架子的立柱、扶手）
    # 稀疏的架子、格栅：三角形面积比包围盒表面积小得多（实心的块、单面的板都在 0.4 以上）
    box = 2 * (c.ext[0] * c.ext[1] + c.ext[1] * c.ext[2] + c.ext[0] * c.ext[2])
    if c.area > 1.0 and c.area < 0.22 * box:
        return 'lattice'
    return ''


def isolated(comps, near=0.45, small=2.0, big=8.0):
    """小件（面积 < small）离所有大件（面积 ≥ big）的包围盒都超过 near 格：飘在外面的（贴花、标志牌、远处的零件）"""
    bigs = [c for c in comps if c.area >= big]
    if not bigs:
        return []
    lo = np.array([c.lo for c in bigs]) - near
    hi = np.array([c.hi for c in bigs]) + near
    out = []
    for c in comps:
        if c.area >= small:
            continue
        if not np.any(np.all((c.hi >= lo) & (c.lo <= hi), axis=1)):
            out.append(c)
    return out


def area_quantile(T, q):
    """三角形按面积加权，中心高度的 q 分位（多高以下占了 q 的面积）"""
    ar = tri_area(T)
    yc = T[:, :, 1].mean(1)
    o = np.argsort(yc)
    cum = np.cumsum(ar[o])
    return float(yc[o][min(len(o) - 1, np.searchsorted(cum, q * cum[-1]))])


def hull_pts(P):
    """一堆点里凸包的顶点（点太少 / 共面就原样）"""
    if len(P) < 5:
        return P
    try:
        return P[ConvexHull(P).vertices]
    except Exception:
        return P


def own_vol(c):
    """一个连通块自己的体积（凸包；单面的板没有体积，按面积 × 0.05 格算）"""
    try:
        v = ConvexHull(c.T.reshape(-1, 3)).volume
    except Exception:
        v = 0.0
    return max(v, 0.05 * c.area)


def clusters(comps, gap=0.12, small=8.0, maxext=2.8):
    """挨着的小块（自己的体积 < small）并成一团（车长塔、瞄准镜常常是几十个小零件拼的，一个一个拿掉哪个都不显眼）；大块照旧一块一块。
    一团最大 maxext 格（不然挨着的小件一个连一个，整个炮塔连成一团）"""
    vol = [own_vol(c) for c in comps]
    sm = [i for i, v in enumerate(vol) if v < small]
    parent = {i: i for i in sm}
    blo = {i: comps[i].lo.copy() for i in sm}
    bhi = {i: comps[i].hi.copy() for i in sm}

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a
    if sm:
        lo = np.array([comps[i].lo for i in sm])
        hi = np.array([comps[i].hi for i in sm])
        pairs = []
        for a in range(len(sm)):
            ok = np.all((hi[a] + gap >= lo) & (hi + gap >= lo[a]), axis=1)
            for b in np.nonzero(ok)[0]:
                if b > a:
                    ext = np.maximum(hi[a], hi[b]) - np.minimum(lo[a], lo[b])
                    pairs.append((float(ext.max()), sm[a], sm[b]))
        pairs.sort()
        for _, a, b in pairs:
            ra, rb = find(a), find(b)
            if ra == rb:
                continue
            nlo, nhi = np.minimum(blo[ra], blo[rb]), np.maximum(bhi[ra], bhi[rb])
            if (nhi - nlo).max() > maxext:
                continue
            parent[rb] = ra
            blo[ra], bhi[ra] = nlo, nhi
    groups = {}
    for i in sm:
        groups.setdefault(find(i), []).append(i)
    out = [comps[i] for i, v in enumerate(vol) if v >= small]
    for g in groups.values():
        if len(g) == 1:
            out.append(comps[g[0]])
        else:
            c = Comp(np.concatenate([comps[i].T for i in g]))
            c.kind = ''
            out.append(c)
    return out


def protrusions(comps, ratio=2.5, minshrink=0.25, maxn=24, only=None):
    """凸出去、把凸包撑出一大片空当的块（拿掉它凸包缩的体积 > ratio × 它自己的体积）：一个一个拿掉（每次拿最过分的），返回拿掉的块。
    only(c)：只看这些块（别的块照算凸包、不拿）"""
    pts = [hull_pts(c.T.reshape(-1, 3)) for c in comps]
    own = [own_vol(c) for c in comps]
    alive = list(range(len(comps)))
    out = []
    for _ in range(maxn):
        P = np.concatenate([pts[i] for i in alive])
        idx = np.concatenate([np.full(len(pts[i]), i) for i in alive])
        H = ConvexHull(P)
        v0 = H.volume
        cont = sorted(set(idx[H.vertices].tolist()))
        best, bi = 0.0, -1
        for i in cont:
            if only is not None and not only(comps[i]):
                continue
            rest = P[idx != i]
            if len(rest) < 5:
                continue
            v1 = ConvexHull(rest).volume
            shrink = v0 - v1
            if shrink > minshrink and shrink > ratio * own[i]:
                sc = shrink - ratio * own[i]
                if sc > best:
                    best, bi = sc, i
        if bi < 0:
            break
        alive.remove(bi)
        out.append(comps[bi])
    return out


# ---------------------------------------------------------------- 三角形按平面 / 区域截：凸包只要点，三角形和截面的交线端点补进去
def clip_points(T, keep, planes):
    """T 的三角形顶点里 keep(点) 为真的 + 三条边和 planes（[(轴, 值)]）交点里 keep 为真的"""
    V = T.reshape(-1, 3)
    out = [V[keep(V)]]
    for ax, val in planes:
        for i, j in ((0, 1), (1, 2), (2, 0)):
            a, b = T[:, i], T[:, j]
            da, db = a[:, ax] - val, b[:, ax] - val
            cross = (da * db) < 0
            if not np.any(cross):
                continue
            t = (da[cross] / (da[cross] - db[cross]))[:, None]
            P = a[cross] + (b[cross] - a[cross]) * t
            P[:, ax] = val
            out.append(P[keep(P)])
    return np.concatenate(out) if out else np.zeros((0, 3))


# ---------------------------------------------------------------- 行走部分（履带、负重轮、侧裙）在哪：两侧各一个盒子
def running_gear(comps, wheels, vd):
    W, L = vd['W'], vd['L']
    belts, rounds = [], []
    for c in comps:
        cx = (c.lo[0] + c.hi[0]) / 2
        if abs(cx) < 0.2 * W or c.lo[1] > 1.2:
            continue
        if c.ext[2] > 0.5 * L and c.ext[0] < 0.3 * W and min(abs(c.lo[0]), abs(c.hi[0])) > 0.12 * W:
            belts.append(c)
        elif 0.6 < c.ext[1] < 3.6 and 0.6 < c.ext[2] < 3.6 and abs(c.ext[1] - c.ext[2]) < 0.3 * max(c.ext[1], c.ext[2]) and c.ext[0] < 1.6:
            rounds.append(c)
    rounds += wheels
    sides = {}
    for s in (-1, 1):
        mine = [c for c in belts + rounds if s * (c.lo[0] + c.hi[0]) > 0]
        if not mine:
            continue
        V = np.concatenate([c.T.reshape(-1, 3) for c in mine])
        ax = np.abs(V[:, 0])
        bs = [c for c in belts if s * (c.lo[0] + c.hi[0]) > 0]
        top = max(c.hi[1] for c in bs) if bs else max(c.hi[1] for c in mine) + 0.3
        # 履带内沿：有整条履带的按履带（2% 分位，避开个别伸进去的件）；只有负重轮的按各个轮内沿的中位数（主动轮、诱导轮的轮毂常常伸进车体里）
        if bs:
            xin = float(np.percentile(np.abs(np.concatenate([c.T.reshape(-1, 3) for c in bs])[:, 0]), 2.0))
        else:
            xin = float(np.median([min(abs(c.lo[0]), abs(c.hi[0])) for c in mine]))
        sides[s] = {'xin': xin, 'xout': float(ax.max()), 'top': float(top),
                    'z0': float(V[:, 2].min()), 'z1': float(V[:, 2].max()), 'n': len(mine), 'belts': len(bs)}
    if len(sides) < 2 and vd.get('rw'):   # 模型里认不出来：照 VehDefs 的负重轮（同 VehModels 零件拼的履带：宽 max(1.2, W × 0.16)）
        R = vd['rw']
        tw = max(1.2, W * 0.16)
        for s in (-1, 1):
            sides[s] = {'xin': R['x'] - tw / 2, 'xout': R['x'] + tw / 2, 'top': R['r'] * 2 + 0.35,
                        'z0': R['z0'] - R['r'] * 1.4, 'z1': R['z1'] + R['r'] * 1.4, 'n': 0, 'belts': 0, 'rw': True}
    return sides


# ---------------------------------------------------------------- 凸多面体：凸包的面并成平面，再从包围盒开始一块一块加「切掉空当最多」的面
def merged_faces(P, ang=5.0, off=0.06):
    """凸包的三角形面按区域生长并成平面（和这一片的平均法线夹角 < ang°、平面偏差 < off 格）：[(法线, d, 面积)]，d = 所有点在法线上的最大投影"""
    H = ConvexHull(P)
    n = H.equations[:, :3]
    TR = P[H.simplices]
    area = tri_area(TR)
    cen = TR.mean(1)
    cosA = math.cos(math.radians(ang))
    done = np.zeros(len(n), bool)
    out = []
    V = P[H.vertices]
    for f in np.argsort(-area):
        if done[f]:
            continue
        grp, stack = [f], [f]
        acc, cacc, A = n[f] * area[f], cen[f] * area[f], area[f]
        done[f] = True
        while stack:
            g = stack.pop()
            for h in H.neighbors[g]:
                if done[h]:
                    continue
                m = acc / max(np.linalg.norm(acc), 1e-12)
                c = cacc / max(A, 1e-12)
                if n[h] @ m > cosA and np.max(np.abs((TR[h] - c) @ m)) < off:
                    done[h] = True
                    grp.append(h)
                    stack.append(h)
                    acc, cacc, A = acc + n[h] * area[h], cacc + cen[h] * area[h], A + area[h]
        m = acc / max(np.linalg.norm(acc), 1e-12)
        out.append((m, float((V @ m).max()), float(area[grp].sum())))
    return out


def polytope(planes, inner):
    """平面（法线, d）围成的凸多面体：顶点、每个平面上那一面的顶点（按转圈排好）和面积"""
    hs = np.array([list(p[0]) + [-p[1]] for p in planes])
    HI = HalfspaceIntersection(hs, inner)
    V = HI.intersections
    V = np.unique(np.round(V, 6), axis=0)
    faces = []
    for nrm, d in planes:
        nrm = np.asarray(nrm)
        on = V[np.abs(V @ nrm - d) < 1e-4]
        if len(on) < 3:
            faces.append((on, 0.0))
            continue
        c = on.mean(0)
        u = np.cross(nrm, [0, 1, 0] if abs(nrm[1]) < 0.9 else [1, 0, 0])
        u /= np.linalg.norm(u)
        v = np.cross(nrm, u)
        q = np.stack([(on - c) @ u, (on - c) @ v], 1)
        order = np.argsort(np.arctan2(q[:, 1], q[:, 0]))
        on, q = on[order], q[order]
        x, y = q[:, 0], q[:, 1]
        a = 0.5 * abs(np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1)))
        faces.append((on, float(a)))
    return V, faces


def fit_planes(P, maxp=MAXP, seed=7, ns=60000):
    """从 P 的包围盒（6 个面）开始，每次加凸包上切掉空当体积最多的那个面，到 maxp 个或者再切也切不了多少；最后去掉多余的（那一面面积 0）"""
    rng = np.random.default_rng(seed)
    cands = [c for c in merged_faces(P) if c[2] > 0.01]
    lo, hi = P.min(0), P.max(0)
    planes = [(np.array([1.0, 0, 0]), hi[0]), (np.array([-1.0, 0, 0]), -lo[0]), (np.array([0, 1.0, 0]), hi[1]),
              (np.array([0, -1.0, 0]), -lo[1]), (np.array([0, 0, 1.0]), hi[2]), (np.array([0, 0, -1.0]), -lo[2])]
    S = rng.uniform(lo, hi, size=(ns, 3))
    cell = float(np.prod(hi - lo)) / ns
    N = np.array([c[0] for c in cands])
    D = np.array([c[1] for c in cands])
    OUT = (S @ N.T) > (D[None, :] + 1e-9)
    inside = np.ones(ns, bool)
    hullv = ConvexHull(P).volume
    while len(planes) < maxp:
        cnt = OUT[inside].sum(0)
        k = int(np.argmax(cnt))
        if cnt[k] * cell < max(0.002 * hullv, 0.02):
            break
        planes.append((N[k], float(D[k])))
        inside &= ~OUT[:, k]
    inner = P[ConvexHull(P).vertices].mean(0)
    V, faces = polytope(planes, inner)
    keep = [i for i, f in enumerate(faces) if f[1] > 0.02]
    planes = [planes[i] for i in keep]
    V, faces = polytope(planes, inner)
    vol = ConvexHull(V).volume
    return planes, faces, V, vol, hullv


# ---------------------------------------------------------------- 一型车：车体 / 炮塔 / 履带拿哪些点
def gun_mantlet(T, gun, muz):
    """炮组里的炮盾：离炮膛轴线（耳轴 gun 往 −Z）比炮管粗得多、在耳轴前 MANT 格以内的三角形（三个顶点都算才要）；炮管、抽烟装置、炮口制退器不要"""
    if T is None or gun is None or len(T) == 0:
        return np.zeros((0, 3, 3)), None
    V = T.reshape(-1, 3)
    r = np.hypot(V[:, 0] - gun[0], V[:, 1] - gun[1])
    a = gun[2] - V[:, 2]   # 在耳轴前多远
    far = (a > max(4.0, (muz or 8) * 0.35)) & (a < (muz or 8) * 0.9)
    rb = float(np.percentile(r[far], 60)) if np.count_nonzero(far) > 20 else 0.3
    ok = ((r > max(0.55, 1.9 * rb)) & (a < 4.2)) | (a < -0.2)
    ok = ok.reshape(-1, 3).all(1)
    return T[ok], rb


def parts(key, vd, info):
    G = load_groups(key)
    tracked = vd['arch'] == 'tracked'
    body = [c for c in components(G.get('Body', np.zeros((0, 3, 3))))]
    wheels = []
    for g, T in G.items():
        if is_wheel(g):
            wheels += components(T)
    dropped = []
    hullc = []
    for c in body:
        j = junk(c)
        if j:
            c.kind = j
            dropped.append(c)
        else:
            hullc.append(c)
    iso = isolated(hullc)
    for c in iso:
        c.kind = 'iso'
    dropped += iso
    hullc = [c for c in hullc if c.kind != 'iso']
    # 整块都在车体顶 / 座圈往上半格以上的车体组零件：是炮塔上的东西放错了组（猎豹的跟踪雷达、搜索雷达）、车顶上的杂物，不算车体
    tur0 = info.get('tur') or vd.get('pivot') or [0, 0, 0]
    yTop = max(vd.get('hullH') or 0, tur0[1]) + 0.5
    for c in hullc:
        if c.lo[1] > yTop:
            c.kind = 'above'
            dropped.append(c)
    hullc = [c for c in hullc if c.kind != 'above']
    out = {'tracked': tracked, 'dropped': dropped, 'wheels': wheels, 'G': G}
    skirt = {}
    if tracked:
        rg = running_gear(body, wheels, vd)
        ys = float(np.mean([rg[s]['top'] for s in rg]))
        # 侧裙板（连挂在上面的爆反块）：在履带外侧、往下盖住履带、竖着的薄板——不算车体，算进履带那一层间隔装甲
        keep = []
        for c in hullc:
            cx = (c.lo[0] + c.hi[0]) / 2
            s = 1 if cx > 0 else -1
            r = rg.get(s)
            if r and min(abs(c.lo[0]), abs(c.hi[0])) >= r['xin'] - 0.25 and c.lo[1] < ys - 0.3 and c.ext[0] < max(0.9, 0.5 * c.ext[1]):
                c.kind = 'skirt'
                sk = skirt.setdefault(s, [0.0, ys])
                sk[0] = max(sk[0], float(np.abs(c.T[..., 0]).max()))
                sk[1] = max(sk[1], min(float(c.hi[1]), ys + 1.5))
                dropped.append(c)
            else:
                keep.append(c)
        # 挨着侧裙板的小零件（爆反块的边框、挂钩）：也算侧裙
        sks = [c for c in dropped if c.kind == 'skirt']
        if sks:
            slo = np.array([c.lo for c in sks]) - 0.25
            shi = np.array([c.hi for c in sks]) + 0.25
            k2 = []
            for c in keep:
                cx = (c.lo[0] + c.hi[0]) / 2
                r = rg.get(1 if cx > 0 else -1)
                if r and c.area < 2.0 and min(abs(c.lo[0]), abs(c.hi[0])) >= r['xin'] and np.any(np.all((c.hi >= slo) & (c.lo <= shi), axis=1)):
                    c.kind = 'skirt'
                    dropped.append(c)
                else:
                    k2.append(c)
            keep = k2
        hullc = keep
        iso = isolated(hullc)
        for c in iso:
            c.kind = 'iso'
        dropped += iso
        hullc = [c for c in hullc if c.kind != 'iso']
    # 车体上凸出去的东西（排气管罩、灯架、拖缆……）把凸包撑出一大片空当的：拿掉
    for c in protrusions(hullc, ratio=4.0, minshrink=0.8, maxn=12):
        c.kind = 'prot'
        dropped.append(c)
    hullc = [c for c in hullc if c.kind != 'prot']
    out['hullc'] = hullc
    TH = np.concatenate([c.T for c in hullc]) if hullc else np.zeros((0, 3, 3))
    if tracked:
        out['rg'] = rg
        xin = {s: rg[s]['xin'] - 0.1 for s in rg}
        xl, xr = -xin.get(-1, 2.5), xin.get(1, 2.5)

        # 下车体：两条履带中间、履带顶往下；贴地那一截（车底往下：履带板的内侧、诱导齿）也截掉
        yb = max(0.0, (vd.get('clear') or 1.0) - 0.35)

        def lower(P):
            return (P[:, 1] <= ys + 1e-6) & (P[:, 1] >= yb - 1e-6) & (P[:, 0] >= xl - 1e-6) & (P[:, 0] <= xr + 1e-6)
        PL = clip_points(TH, lower, [(1, ys), (1, yb), (0, xl), (0, xr)])

        # 上车体：履带顶往上；顶上零碎（车长塔、潜望镜、把手）按面积 97% 分位的高度往上 0.1 格封顶（不然车顶被撑成一个空心的尖顶）
        TU = TH[TH[:, :, 1].mean(1) >= ys]
        hcap = area_quantile(TU, 0.97) + 0.1 if len(TU) else 1e9
        hcap = max(hcap, ys + 0.5)
        out['hcap'] = hcap

        def upper(P):
            return (P[:, 1] >= ys - 1e-6) & (P[:, 1] <= hcap + 1e-6)
        PU = clip_points(TH, upper, [(1, ys), (1, hcap)])
        # 翼子板 / 挡泥板伸到车头、车尾外面的那截（履带上方、比中间那段车体还靠前 / 靠后）：削掉
        mid = (PU[:, 0] > xl + 0.3) & (PU[:, 0] < xr - 0.3)
        if np.count_nonzero(mid) > 10:
            zc0, zc1 = PU[mid, 2].min() - 0.3, PU[mid, 2].max() + 0.3
            PU = PU[mid | ((PU[:, 2] >= zc0) & (PU[:, 2] <= zc1))]
        out['ys'] = ys
        out['hull'] = [PU, PL]
        # 两侧的履带盒：从履带内沿到最外面（侧裙板、挂在侧裙上的爆反块都算），从地面到履带顶
        boxes = {}
        V = TH.reshape(-1, 3)
        for s in (-1, 1):
            r = rg[s]
            side = V[(s * V[:, 0] > r['xin']) & (V[:, 1] < ys) & (V[:, 2] > r['z0'] - 0.5) & (V[:, 2] < r['z1'] + 0.5)]
            xo = max(r['xout'], float(np.abs(side[:, 0]).max()) if len(side) else 0)
            sk = skirt.get(s)
            top = ys
            if sk:
                xo, top = max(xo, sk[0]), max(ys, sk[1])
            boxes[s] = (r['xin'], xo, 0.0, top, r['z0'], r['z1'])
        out['trk'] = boxes
    else:
        hcap = area_quantile(TH, 0.97) + 0.1 if len(TH) else 1e9
        hcap = max(hcap, float(TH[..., 1].min()) + 1.0) if len(TH) else hcap
        out['hcap'] = hcap
        out['hull'] = [clip_points(TH, lambda P: P[:, 1] <= hcap + 1e-6, [(1, hcap)])]
    # 炮塔：炮塔组 + 炮盾，炮塔系（原点炮塔转轴）
    tur = info.get('tur') or vd.get('pivot')
    TT = [G[g] for g in G if g.startswith('Turret')]
    TG, rb = gun_mantlet(G.get('Gun'), info.get('gun'), info.get('muz'))
    out['rb'] = rb
    out['mant'] = TG
    tc = []
    mant = set()
    for gi, T in enumerate(TT + ([TG] if len(TG) else [])):
        for c in components(T):
            j = junk(c)
            e = np.sort(c.ext)
            if not j and e[2] > 4.0 and e[1] < 0.9:
                j = 'rod'   # 炮塔组里的长杆：炮管、机枪管、天线杆
            if j:
                c.kind = j
                dropped.append(c)
            else:
                tc.append(c)
                if gi == len(TT):
                    mant.add(id(c))
    iso = isolated(tc, big=4.0)
    for c in iso:
        c.kind = 'iso'
    dropped += iso
    tc = [c for c in tc if c.kind != 'iso']
    out['tur'] = tur
    boxes = []
    mantc = [c for c in tc if id(c) in mant]
    tc = clusters([c for c in tc if id(c) not in mant]) + mantc
    if tc:
        # 炮塔顶上凸出来的车长塔、瞄准镜座、舱盖、机枪架、遥控武器站：拿掉（不然炮塔顶被拉成一个空心的尖顶）；够大够实的留成小盒子（③，炮塔系）——
        #   先认「坐在炮塔顶上」的（整块都在炮塔顶面以上：顶面 = 炮塔各块按面积的 85% 分位高），再按凸包认别处凸出去的
        Tn = np.concatenate([c.T for c in tc if id(c) not in mant]) if len(tc) > len(mantc) else None
        prot = []
        if Tn is not None:
            ar = tri_area(Tn)
            yc = Tn[:, :, 1].mean(1)
            o = np.argsort(yc)
            cum = np.cumsum(ar[o])
            yroof = float(yc[o][np.searchsorted(cum, 0.85 * cum[-1])])
            out['yroof'] = yroof
            sit = [c for c in tc if id(c) not in mant and c.lo[1] > yroof - 0.15]
            prot += sit
            tc = [c for c in tc if not any(c is s for s in sit)]
        prot += protrusions(tc, ratio=2.0, minshrink=0.2, maxn=30, only=lambda c: id(c) not in mant)
        for c in prot:
            c.kind = 'roof'
            dropped.append(c)
            if np.sort(c.ext)[0] >= 0.3 and own_vol(c) >= 0.12:
                boxes.append([c.lo - np.array(tur), c.hi - np.array(tur)])
        tc = [c for c in tc if c.kind != 'roof']
        # 挨着的盒子并成一个（车长塔的座圈、舱盖、潜望镜常常是几块）
        merged = True
        while merged:
            merged = False
            for i in range(len(boxes)):
                for j in range(i + 1, len(boxes)):
                    a, b = boxes[i], boxes[j]
                    if np.all(a[1] + 0.15 >= b[0]) and np.all(b[1] + 0.15 >= a[0]):
                        boxes[i] = [np.minimum(a[0], b[0]), np.maximum(a[1], b[1])]
                        boxes.pop(j)
                        merged = True
                        break
                if merged:
                    break
        boxes.sort(key=lambda b: -float(np.prod(b[1] - b[0])))
        boxes = [list(b[0]) + list(b[1]) for b in boxes[:4]]
    out['boxes'] = boxes
    out['turc'] = tc
    if tc:
        # 炮塔篮（伸进车体里的那截）不算：车体顶在炮塔转轴附近有多高（车体的点里离转轴水平 3 格以内的 90% 分位），往下 0.35 格截
        #   （炮盾不截；没有炮塔的歼击车——炮在车体正面的球形炮盾里，型号表 turret.arc——不截）
        HP = out['hull'][0]
        near = HP[np.hypot(HP[:, 0] - tur[0], HP[:, 2] - tur[2]) < 3.0] if len(HP) else HP
        roof = float(np.percentile(near[:, 1], 75)) if len(near) > 20 else tur[1]
        ycut = SPEC.get(key, {}).get('ycut', roof - 0.35)
        if vd.get('arc'):
            ycut = -1e9
        out['ycut'] = ycut
        TC = np.concatenate([c.T for c in tc])
        if mantc and ycut > -1e8 and SPEC.get(key, {}).get('mantcut', True):
            mlo = min(float(c.lo[1]) for c in mantc)
            ycut = min(ycut, mlo)
        # 顶上再留下来的零碎（舱盖的把手、天线座）还会把炮塔顶撑成一个小尖顶：按面积 97% 分位的高度往上 0.1 格封顶
        ar = tri_area(TC)
        yc = TC[:, :, 1].mean(1)
        o = np.argsort(yc)
        cum = np.cumsum(ar[o])
        ycap = float(yc[o][min(len(o) - 1, np.searchsorted(cum, 0.97 * cum[-1]))]) + 0.1
        ycap = max(ycap, ycut + 0.5)
        out['ycap'] = ycap
        P = clip_points(TC, lambda Q: (Q[:, 1] >= ycut - 1e-6) & (Q[:, 1] <= ycap + 1e-6), [(1, ycut), (1, ycap)])
        out['turP'] = P - np.array(tur)
    return out


# ---------------------------------------------------------------- 三视图（--png）：灰的是模型、红线车体多面体、橙线炮塔、蓝框履带、绿框车长塔 / 镜座、灰框命中盒 Root
def render(path, key, vd, out, fits, S=26):
    from PIL import Image, ImageDraw
    G = out['G']
    allT = np.concatenate([T for g, T in G.items()])
    lo = np.minimum(allT.reshape(-1, 3).min(0), [-vd['W'] / 2, 0, -vd['L'] / 2]) - 1
    hi = np.maximum(allT.reshape(-1, 3).max(0), [vd['W'] / 2, vd['H'], vd['L'] / 2]) + 1
    views = [('side', 2, 1, -1), ('top', 2, 0, 1), ('front', 0, 1, -1)]
    sizes = [(int((hi[u] - lo[u]) * S), int((hi[v] - lo[v]) * S)) for _, u, v, _ in views]
    Wd = max(w for w, _ in sizes)
    img = Image.new('RGB', (Wd, sum(h for _, h in sizes) + 10 * len(sizes)), (250, 250, 250))
    dr = ImageDraw.Draw(img)
    y0 = 0
    tur = np.array(out['tur']) if out.get('tur') is not None else np.zeros(3)
    for (name, u, v, sv), (w, h) in zip(views, sizes):
        def pr(P, u=u, v=v, sv=sv, y0=y0, h=h):
            x = (P[..., u] - lo[u]) * S
            yy = (hi[v] - P[..., v]) * S if sv < 0 else (P[..., v] - lo[v]) * S
            return x, yy + y0
        x, yy = pr(allT)
        for i in range(len(allT)):
            dr.polygon([(x[i, 0], yy[i, 0]), (x[i, 1], yy[i, 1]), (x[i, 2], yy[i, 2])], fill=(196, 196, 196))
        # 命中盒 Root
        box = np.array([[-vd['W'] / 2, 0, -vd['L'] / 2], [vd['W'] / 2, vd['H'], vd['L'] / 2]])
        bx, by = pr(box)
        dr.rectangle([min(bx), min(by), max(bx), max(by)], outline=(90, 90, 90))
        for kind, col, off in fits:
            for on, a in kind['faces']:
                if len(on) < 3:
                    continue
                P = on + off
                px, py = pr(P)
                pts = list(zip(px, py))
                dr.line(pts + [pts[0]], fill=col, width=1)
        for s, b in (out.get('trk') or {}).items():
            x0, x1 = sorted((s * b[0], s * b[1]))
            P = np.array([[x0, b[2], b[4]], [x1, b[3], b[5]]])
            px, py = pr(P)
            dr.rectangle([min(px), min(py), max(px), max(py)], outline=(40, 80, 220))
        for b in out.get('boxes') or []:
            P = np.array([b[:3], b[3:]]) + tur
            px, py = pr(P)
            dr.rectangle([min(px), min(py), max(px), max(py)], outline=(20, 160, 40))
        dr.text((4, y0 + 2), '%s %s' % (key, name), fill=(0, 0, 0))
        y0 += h + 10
    img.save(path)


# ---------------------------------------------------------------- 每个平面标类别：1 正面 2 侧面 3 后面 4 顶 5 底 6 分界面（上下两块车体之间，不算装甲）
F, S_, R_, T_, B_, INT = 1, 2, 3, 4, 5, 6


def classify(n, c, lo, hi, turret, ys=None, lower=False, upper=False):
    """n 法线、c 那一面的中心；lo / hi 这块多面体的范围。车头那一截朝前斜的面（M1 那种 82° 的首上、朝下的首下）算正面，
    车尾那一截朝后斜的算后面；别的按法线：朝上（仰角 > 53°）顶、朝下底，水平分量里前后大就正面 / 后面，左右大就侧面"""
    if ys is not None:
        if lower and n[1] > 0.999 and c[1] > ys - 0.02:
            return INT
        if upper and n[1] < -0.999 and c[1] < ys + 0.02:
            return B_
    L = hi[2] - lo[2]
    fz = lo[2] + (0.45 if turret else 0.25) * L   # 前面那一截
    rz = hi[2] - (0.30 if turret else 0.25) * L
    lim = 0.75 if turret else 0.8
    if n[1] >= lim or n[1] <= -lim:
        if n[2] < (-0.25 if turret else -0.08) and c[2] < fz and n[1] > -0.95:
            return F
        if n[2] > (0.25 if turret else 0.08) and c[2] > rz and n[1] > -0.95:
            return R_
        return T_ if n[1] > 0 else B_
    # 炮塔前半截斜着朝前的（M1、豹 2 那种 50° 上下的炮塔颊板）也算正面：法线离正前方 60° 以内
    if turret and n[2] < -0.5 and c[2] < fz:
        return F
    if abs(n[2]) >= abs(n[0]):
        return F if n[2] < 0 else R_
    return S_


def fmt(x, nd=3):
    s = ('%.' + str(nd) + 'f') % x
    if '.' in s:
        s = s.rstrip('0').rstrip('.')
    return '0' if s in ('-0', '') else s


def fit_model(key, vd, info):
    """一型：车体（1～2 块）、炮塔、炮盾、车长塔 / 镜座、履带，连报告用的数"""
    o = parts(key, vd, info)
    res = {'key': key, 'hull': [], 'tur': None, 'o': o}
    nh = len(o['hull'])
    for i, P in enumerate(o['hull']):
        if len(P) < 10:
            continue
        planes, faces, V, vol, hv = fit_planes(P)
        lo, hi = V.min(0), V.max(0)
        cls = [classify(p[0], f[0].mean(0) if len(f[0]) else V.mean(0), lo, hi, False, o.get('ys'), lower=(nh == 2 and i == 1), upper=(nh == 2 and i == 0))
               for p, f in zip(planes, faces)]
        res['hull'].append({'planes': planes, 'faces': faces, 'cls': cls, 'V': V, 'vol': vol, 'hv': hv})
    if o.get('turP') is not None and len(o['turP']) >= 10:
        planes, faces, V, vol, hv = fit_planes(o['turP'])
        lo, hi = V.min(0), V.max(0)
        cls = [classify(p[0], f[0].mean(0) if len(f[0]) else V.mean(0), lo, hi, True) for p, f in zip(planes, faces)]
        res['tur'] = {'planes': planes, 'faces': faces, 'cls': cls, 'V': V, 'vol': vol, 'hv': hv}
    # 炮盾（炮塔系）：炮组里留下的那部分的包围盒
    M = o['mant']
    if len(M):
        P = M.reshape(-1, 3) - np.array(o['tur'])
        res['mant'] = [float(v) for v in list(P.min(0)) + list(P.max(0))]
    # 车长塔 / 镜座：离型号表的车长位（炮塔系）最近的排第一
    bx = [list(map(float, b)) for b in o.get('boxes') or []]
    cup = vd.get('cupola')
    if cup and len(bx) > 1:
        bx.sort(key=lambda b: math.hypot((b[0] + b[3]) / 2 - cup[0], (b[2] + b[5]) / 2 - cup[2]))
    res['boxes'] = bx
    # 车体（连履带盒）伸出命中盒 Root（W × H × L）超过 0.3 格的：记一个车体的包围盒 hb，服务器照它另放一个不挡人的命中盒
    #   （Root 的大小别的地方拿来算车和车相撞，不动它）
    W2, H, L2 = vd['W'] / 2, vd['H'], vd['L'] / 2
    res['trk'] = dict(o.get('trk') or {})
    lo = np.array([-W2, 0.0, -L2])
    hi = np.array([W2, H, L2])
    for p in res['hull']:
        lo = np.minimum(lo, p['V'].min(0))
        hi = np.maximum(hi, p['V'].max(0))
    for s, b in res['trk'].items():
        x0, x1 = sorted((s * b[0], s * b[1]))
        lo = np.minimum(lo, [x0, b[2], b[4]])
        hi = np.maximum(hi, [x1, b[3], b[5]])
    over = float(max(np.max(np.array([-W2, 0.0, -L2]) - lo), np.max(hi - np.array([W2, H, L2]))))
    res['hover'] = over
    if over > 0.3:
        res['hb'] = [float(v) for v in list(lo) + list(hi)]
    # 炮塔多面体（连车长塔）在炮塔系的包围盒：服务器照它放跟着炮塔转的命中盒（炮塔转到侧面时尾舱伸出 Root 的那截也打得着）
    if res['tur']:
        V = res['tur']['V']
        lo, hi = V.min(0), V.max(0)
        for b in bx:
            lo = np.minimum(lo, b[:3])
            hi = np.maximum(hi, b[3:])
        res['tbb'] = [float(v) for v in list(lo) + list(hi)]
    return res


def report(res, vd, ids):
    """面数、多面体范围（+% 是比凸包大多少）、和命中盒 Root（W × H × L）比凸出去多少：车体（连履带、侧裙）超 0.3 格的另放车体命中盒，
    炮塔转到哪都伸出 Root 的另放跟着炮塔转的炮塔命中盒（服务器 Armor.lua）"""
    W2, H = vd['W'] / 2, vd['H']
    parts_ = []
    for i, p in enumerate(res['hull']):
        V = p['V']
        lo, hi = V.min(0), V.max(0)
        parts_.append('车体%s %d 面 x %.2f..%.2f y %.2f..%.2f z %.2f..%.2f（+%.0f%%）' % (('上', '下')[i] if len(res['hull']) == 2 else '', len(p['planes']),
                      lo[0], hi[0], lo[1], hi[1], lo[2], hi[2], (p['vol'] / p['hv'] - 1) * 100))
    tur = '没有炮塔'
    tout = 0.0
    if res['tur']:
        V = res['tur']['V']
        piv = np.array(res['o']['tur'])
        r = float(np.max(np.hypot(V[:, 0], V[:, 2])))
        top = float(V[:, 1].max() + piv[1])
        tout = max(0, abs(piv[0]) + r - W2, top - H)
        tur = '炮塔 %d 面 半径 %.2f 顶 %.2f（+%.0f%%）%s' % (len(res['tur']['planes']), r, top, (res['tur']['vol'] / res['tur']['hv'] - 1) * 100,
                                                       ' 炮盾' if res.get('mant') else '')
    hov = res['hover']
    log('%-9s %-24s W %.1f H %.1f L %.1f | %s | %s | 车长塔/镜座 %d | 车体超 Root %.2f%s | 炮塔转起来超 Root %.2f%s' % (
        res['key'], ','.join(sorted(ids))[:24], vd['W'], vd['H'], vd['L'], '；'.join(parts_), tur, len(res['boxes']),
        hov, '（放车体命中盒）' if hov > 0.3 else '', tout, '（放炮塔命中盒）' if tout > 0.3 else ''))
    return hov, tout


def main(argv):
    png = None
    if '--png' in argv:
        i = argv.index('--png')
        png = argv[i + 1]
        argv = argv[:i] + argv[i + 2:]
        os.makedirs(png, exist_ok=True)
    data = game_data()
    veh, im = data['veh'], data['im']
    bykey = {}
    for vid, v in veh.items():
        if v.get('model') and v['cat'] in ('tank', 'apc', 'aa', 'arty'):
            bykey.setdefault(v['model'], []).append(vid)
    keys = argv or sorted(bykey)
    old = {}
    if argv and os.path.exists(OUT):   # 只重算一部分：别的型号照旧（读回原来那几行）
        cur, lines = None, []
        for ln in open(OUT, encoding='utf-8').read().split('\n'):
            # （12-01 夜修：原来还要求这一行以「{」结尾——履带车的头一行是「  bmp1 = { ys = 3.35,」，对不上，只重算一型时 29 型履带车全丢了）
            if ln.startswith('  ') and not ln.startswith('    ') and ' = {' in ln:
                cur = ln.split('=')[0].strip()
                lines = [ln]
            elif cur:
                lines.append(ln)
                if ln == '  },':
                    old[cur] = lines
                    cur = None
    results = []
    for key in keys:
        if key not in bykey:
            log('%s：没有哪一型车用这个模型，跳过' % key)
            continue
        vid = sorted(bykey[key])[0]
        vd = veh[vid]
        if SPEC.get(key, {}).get('param'):
            log('%-9s %-28s → 不拟合，游戏里按型号表尺寸的参数化外形（%s）' % (key, ','.join(sorted(bykey[key]))[:28], SPEC[key]['param']))
            old.pop(key, None)
            continue
        res = fit_model(key, vd, im.get(key) or {})
        report(res, vd, bykey[key])
        results.append(res)
        if png:
            fits = [({'faces': p['faces']}, (220, 30, 30), np.zeros(3)) for p in res['hull']]
            if res['tur']:
                fits.append(({'faces': res['tur']['faces']}, (240, 140, 0), np.array(res['o']['tur'])))
            render(os.path.join(png, key + '.png'), key, vd, res['o'], fits)
    write_lua(results, old)
    log('写好了', os.path.relpath(OUT, ROOT), '（%d 型%s）' % (len(results), '，其余照旧' if old else ''))


def write_lua(results, old=None):
    L = ['--!optimize 2',   # 大表：Luau 优化级别（原来每次生成完手加，12-16 收进生成器）
         '-- 自动生成（python3 -I tools/models/armorfit.py），别手改：每型车按原模型（models/veh/<键>.glb）拟合的装甲外形——炮弹打在这上面才算打中（WtDamage.hitPlate），',
         '--   不再是整辆车一个隐形方盒（服务器的 Root 还在，只用来让射线先碰到车）。单位格；车体在底座系（原点车底中心，X 右、Y 上、−Z 朝前），',
         '--   炮塔在炮塔系（原点 = 炮塔转轴 = VehDefs turret.pivot，跟着炮塔转，W.toTur）。',
         '--   h 车体凸多面体（履带车两块：履带顶往上全宽一块、往下两条履带中间一块；轮式车一块）、t 炮塔凸多面体：每个平面 6 个数——',
         '--     朝外的法线 x y z、d（n·p ≤ d 在里面）、类（1 正面 2 侧面 3 后面 4 顶 5 底 6 两块车体的分界面，不算装甲）、这一面的面积（格²）',
         '--   ys 上下两块车体分在多高；tb 炮塔多面体最低处（炮塔系 y，座圈那一圈从这往上算）；tbb 炮塔（连车长塔）在炮塔系的包围盒；',
         '--   m 炮盾的范围 { x0, y0, z0, x1, y1, z1 }（炮塔系）；c 炮塔顶上的车长塔 / 瞄准镜座（炮塔系的盒子，第一个离型号表的车长位最近）；',
         '--   k 左右履带连侧裙的盒子 { 内沿 |x|, 外沿 |x|, y0, y1, z0, z1 }（底座系）；',
         '--   hb 车体（连履带、侧裙）伸出服务器命中盒 Root 超过 0.3 格的型号：车体的包围盒 { x0, y0, z0, x1, y1, z1 }（底座系，Armor.lua 照它另放一个命中盒）',
         'return {']
    blocks = dict(old or {})
    for r in results:
        o = r['o']
        B = []
        head = '  %s = {' % r['key']
        if o.get('ys') is not None:
            head += ' ys = %s,' % fmt(o['ys'], 2)
        B.append(head)

        def planes_lua(p):
            out = []
            for (n, d), c, (_, a) in zip(p['planes'], p['cls'], p['faces']):
                out.append('%s,%s,%s,%s,%d,%s' % (fmt(n[0]), fmt(n[1]), fmt(n[2]), fmt(d, 2), c, fmt(a, 1)))
            return ', '.join(out)
        B.append('    h = {')
        for p in r['hull']:
            B.append('      { %s },' % planes_lua(p))
        B.append('    },')
        if r['tur']:
            B.append('    t = { %s },' % planes_lua(r['tur']))
            B.append('    tb = %s, tbb = { %s },' % (fmt(float(r['tur']['V'][:, 1].min()), 2), ', '.join(fmt(v, 2) for v in r['tbb'])))
        if r.get('mant'):
            B.append('    m = { %s },' % ', '.join(fmt(v, 2) for v in r['mant']))
        if r['boxes']:
            B.append('    c = { %s },' % ', '.join('{ %s }' % ', '.join(fmt(v, 2) for v in b) for b in r['boxes']))
        if r['trk']:
            B.append('    k = { %s },' % ', '.join('{ %s }' % ', '.join(fmt(v, 2) for v in r['trk'][s]) for s in (-1, 1)))
        if r.get('hb'):
            B.append('    hb = { %s },' % ', '.join(fmt(v, 2) for v in r['hb']))
        B.append('  },')
        blocks[r['key']] = B
    for k in sorted(blocks):
        L += blocks[k]
    L.append('}')
    open(OUT, 'w', encoding='utf-8').write('\n'.join(L) + '\n')


if __name__ == '__main__':
    main(sys.argv[1:])
