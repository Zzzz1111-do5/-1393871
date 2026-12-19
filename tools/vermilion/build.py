# 《赤桥雪谷》：从 codex 的 Blender 源文件（先用 dump.py 取成中间文件）生成游戏里的数据模块和模型文件。
#   python3 -I tools/vermilion/build.py <中间文件目录> [heights] [mat] [struct] [flora] [far] [ground] [minimap] [data]（不写步骤 = 全做）
#   · heights → src/ReplicatedStorage/VermilionH1..H5.lua（高程：谷地 4 米一格 + 河两岸 / 镇上 2 米一格，谷外的山 16 米、50 米两档）
#   · mat     → VermilionMat.lua（地表材质，2 米一格，按行做游程）
#   · struct  → models/vermilion/vermilion_town.glb、vermilion_sites.glb + VermilionMeta.lua（建筑、桥、掩体：每件一块网格 + 碰撞盒）
#   · flora   → models/vermilion/vermilion_flora.glb（树 / 岩石原型）、vermilion_forest.glb（远景林块）+ VermilionFlora.lua（散布表）
#   · far     → models/vermilion/vermilion_far.glb（谷外的雪山）+ 元数据
#   · minimap → models/vermilion/vermilion_map.glb（小地图：Blender 里那张 4096² 地表图切成 4 × 4 张）
#   坐标、比例见 vplib.py；地形函数的数学见 terrain_np.py（和 MapVermilion.lua 一模一样的算法，测试拿它对数）
import sys, os, json
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import numpy as np
from vplib import *
import terrain_np as TN

ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
RS = os.path.join(ROOT, 'src', 'ReplicatedStorage')
MODELS = os.path.join(ROOT, 'models', 'vermilion')
CACHE = sys.argv[1]
STEPS = set(sys.argv[2:]) or {'heights', 'mat', 'struct', 'flora', 'far', 'ground', 'minimap', 'data'}
os.makedirs(MODELS, exist_ok=True)
HEAD = '--!optimize 2\n-- 自动生成（tools/vermilion/build.py），别手改：《赤桥雪谷》'

# ---------------------------------------------------------------- 磨平草场 / 田里的小起伏（12-19 用户「地面有点粗糙」）
#   codex 的地形上有一层几十厘米高、几米宽的小起伏（雕刻的噪声）。原样搬过来：坦克在草场上每走 2 格车身俯仰要变 0.32°（阿哈加尔 0.06°、
#   这张图的柏油路上 0.10°），一路在抖；Roblox 的体素地形看上去也是一个个小鼓包。这里只把这层小起伏磨掉（高斯 σ = SMOOTH_SIG 米：
#   8 米以下的波纹去掉九成多，三十米以上的坡、丘基本不动），而且只磨能开车的软地面——下面这些地方一格不动：
#   · 河和水边 8 米（河道、浅滩、河岸照原样：水深、过河的地方都不变）
#   · 陡的地方（坡度 > 0.45：河岸、田埂、路堑、谷边的岩壁）和它旁边 4 米
#   · 岩石 / 板岩 / 石灰岩（谷边的岩坡、采石场：本来就该颠）
#   · 房子、桥、工场、车场周围 6 米，掩体脚下 2 米（它们的高度是 Blender 里定死的：地面动了会悬空 / 埋进去）
#   · 谷边 60 米（和谷外的山、导入的雪山网格接着）
#   离这些地方三四格以外才全力磨，中间过渡；每一格最多改 SMOOTH_MAX 米（比这大的起伏是真的地形，留着）。
#   树、岩石的高度是游戏里照地形函数现算的，跟着走；远景林块（vermilion_forest.glb）里树根的高度差几厘米到二三十厘米，远处看不出来
SMOOTH_SIG, SMOOTH_MAX = 4.0, 0.4
def _gauss(A, sig):
    r = int(np.ceil(sig * 3)); x = np.arange(-r, r + 1); k = np.exp(-x * x / (2 * sig * sig)); k /= k.sum()
    P = np.pad(A, r, mode='edge'); B = np.zeros_like(A)
    for i, w in enumerate(k): B += w * P[i:i + A.shape[0], r:r + A.shape[1]]
    P = np.pad(B, r, mode='edge'); C = np.zeros_like(A)
    for i, w in enumerate(k): C += w * P[r:r + A.shape[0], i:i + A.shape[1]]
    return C
def _dilate(M, n):
    M = M.copy()
    for _ in range(n):
        N = M.copy()
        N[1:, :] |= M[:-1, :]; N[:-1, :] |= M[1:, :]; N[:, 1:] |= M[:, :-1]; N[:, :-1] |= M[:, 1:]
        M = N
    return M
def valley_smooth(info=None):
    """谷地高程（米，2 米一格，[iy 往北, ix 往东]，2001 × 2001）磨掉小起伏以后的样子；info 是个 dict 的话把统计数写进去"""
    H = np.load(os.path.join(CACHE, 'valley_h2.npy')).astype(np.float64)
    n = H.shape[0]
    keep = _dilate(H < 1.0, 4)                                                    # 河、水边
    Hl = _gauss(H, 1.5)
    gx = np.zeros_like(H); gy = np.zeros_like(H)
    gx[:, 1:-1] = (Hl[:, 2:] - Hl[:, :-2]) / 4; gy[1:-1, :] = (Hl[2:, :] - Hl[:-2, :]) / 4
    keep |= _dilate(np.hypot(gx, gy) > 0.45, 2)                                   # 陡的地方
    Mc = np.load(os.path.join(CACHE, 'codex_m.npy'))                              # [往南, 往东]，1.25 米
    xs = -2000.0 + 2.0 * np.arange(n)
    col = np.clip(np.floor((xs + 2000.0) / 1.25).astype(int), 0, Mc.shape[1] - 1)
    row = np.clip(np.floor((2000.0 - xs) / 1.25).astype(int), 0, Mc.shape[0] - 1)   # 第 iy 行（y = xs[iy]）在材质图的哪一行
    hard = np.isin(Mc[np.ix_(row, col)], (3, 8, 21))                              # 板岩、岩石、石灰岩
    keep |= _dilate(hard, 1)
    # 房子、桥、工场、车场周围 6 米不动；掩体（一段段的矮墙、沙袋，摆在草场上）只留它脚下那一圈 2 米；
    #   路边的里程桩、电线、旗杆不留（东西小，地面动几厘米看不出来——留的话沿路两边一长条都磨不到）
    meta = json.load(open(os.path.join(CACHE, 'struct.json')))
    st = np.load(os.path.join(CACHE, 'struct.npz'))
    GROW = {'bridge': 3, 'town': 3, 'works': 3, 'farm': 3, 'depot': 3, 'cover': 1}
    for grow in sorted(set(GROW.values())):
        near = np.zeros_like(keep)
        for name in sorted(meta):
            v = meta[name]
            if GROW.get(v['kind']) != grow: continue
            T = st['P%d' % v['i']].astype(np.float64)
            pts = np.concatenate([T.reshape(-1, 3), T.mean(1)])
            ix = np.rint((pts[:, 0] + 2000) / 2).astype(int); iy = np.rint((pts[:, 1] + 2000) / 2).astype(int)
            ok = (ix >= 0) & (ix < n) & (iy >= 0) & (iy < n)
            near[iy[ok], ix[ok]] = True
        keep |= _dilate(near, grow)
    keep[:30, :] = True; keep[-30:, :] = True; keep[:, :30] = True; keep[:, -30:] = True   # 谷边
    u = (~keep).astype(np.float64)
    # 磨多少：不动的那一片里面是 0，往外三四格升到 1。零星一两格的「不动」（草场中间的一粒岩石材质、单独一格陡坎）照周围一起磨——
    #   留着它的话周围都平了、它自己成了一个尖（第一版就是这样：细表和粗表的接缝上差出 0.19 格）
    #   过渡要宽（八九格 = 十几米）：不动的那一片边上，磨过的面常常比原来低 / 高二三十厘米（磨掉了一道小埂），过渡窄了这二三十厘米
    #   在两三格里接上，自己又成了一道坎
    gk = _gauss(u, 3.0)
    w = np.clip((gk - 0.5) * 2, 0, 1)
    w = w * w * (3 - 2 * w)
    keep = gk <= 0.5
    sig = SMOOTH_SIG / 2.0
    Hs = _gauss(H * u, sig) / np.maximum(_gauss(u, sig), 1e-6)                    # 只拿能磨的格子去平均：河、崖的高度不抹进来
    d = np.clip(w * (Hs - H), -SMOOTH_MAX, SMOOTH_MAX)
    if info is not None:
        a = np.abs(d); full = w > 0.99
        info.update(keep=float(keep.mean()), full=float(full.mean()), med=float(np.median(a[full])), p99=float(np.percentile(a[full], 99)),
                    mx=float(a.max()), clamped=int((np.abs(w * (Hs - H)) > SMOOTH_MAX).sum()), kept_change=float(a[keep].max()))
    return H + d

def stitch(g):
    """细表（2 米一格）挨着粗表（4 米一格）的那几条边：细表多出来的那一半节点改成粗表在那儿插出来的值——两边的高度函数在接缝上就一样了
    （差不超过半级量化 = 0.05 格；原来各取各的样，地形在接缝上有个小折角的地方两边差到 0.1 格上下）。就地改 g['F1']、g['F2']。"""
    C, F1, F2 = g['C'], g['F1'], g['F2']
    def mid(a, b): return np.rint((a.astype(np.float64) + b.astype(np.float64)) / 2).astype(F1.dtype)
    # F1（|x| <= 1120，南北通长；行 r：z = -5600 + 5.6 r）东西两条边，|z| > 1120 的那两截挨着粗表（中间那一截挨着 F2：同样的取样，本来就一样）
    r = np.arange(1, F1.shape[0], 2)
    z = -5600 + 5.6 * r
    r = r[np.abs(z) > 1120 + 1e-6]
    for col_f, col_c in ((0, 400), (F1.shape[1] - 1, 600)):
        F1[r, col_f] = mid(C[(r - 1) // 2, col_c], C[(r + 1) // 2, col_c])
    # F2（|x| <= 2240、|z| <= 1120；行 r：z = -1120 + 5.6 r，列 k：x = -2240 + 5.6 k）
    r = np.arange(1, F2.shape[0], 2)                                    # 东西两条边：整条挨着粗表
    for col_f, col_c in ((0, 300), (F2.shape[1] - 1, 700)):
        F2[r, col_f] = mid(C[400 + (r - 1) // 2, col_c], C[400 + (r + 1) // 2, col_c])
    k = np.arange(1, F2.shape[1], 2)                                    # 南北两条边：|x| > 1120 的那两截挨着粗表（中间挨着 F1）
    x = -2240 + 5.6 * k
    k = k[np.abs(x) > 1120 + 1e-6]
    for row_f, row_c in ((0, 400), (F2.shape[0] - 1, 600)):
        F2[row_f, k] = mid(C[row_c, 300 + (k - 1) // 2], C[row_c, 300 + (k + 1) // 2])

def load_grids():
    """游戏里用的五张网格。谷地三张（C、F1、F2）照磨过的地形取样；谷外两张（M、FAR）照原样（和导入的雪山网格一字不差）"""
    p0 = os.path.join(CACHE, 'grids.npz')
    if not os.path.exists(p0):
        src = TN.Src(CACHE, os.path.join(CACHE, 'valley_h2.npy'))
        np.savez_compressed(p0, **TN.build_grids(src))
    g = dict(np.load(p0))
    # 12-19 晚：改成直接沿用 codex 的 Roblox 工程（codex 的零件、地表都是照原来的高低摆的）——高程回到原样，不磨了。
    #   想再磨（自己转换的那一套）：环境变量 VP_SMOOTH=1
    if os.environ.get('VP_SMOOTH') != '1': return g
    ps = os.path.join(CACHE, 'grids_s%03d_%03d.npz' % (round(SMOOTH_SIG * 10), round(SMOOTH_MAX * 100)))
    if not os.path.exists(ps):
        info = {}
        src = TN.Src(CACHE, os.path.join(CACHE, 'valley_h2.npy'))
        src.H = valley_smooth(info)
        gs = TN.build_grids(src)
        stitch(gs)
        np.savez_compressed(ps, C=gs['C'], F1=gs['F1'], F2=gs['F2'])
        print('   磨平：%.1f%% 的格子不动、%.1f%% 全力磨（改动中位 %.3f 米、99%% %.3f 米、最大 %.2f 米，封顶的 %d 格）；不动的格子改动 %.5f' % (
            info['keep'] * 100, info['full'] * 100, info['med'], info['p99'], info['mx'], info['clamped'], info['kept_change']))
    gs = np.load(ps)
    for k in ('C', 'F1', 'F2'): g[k] = gs[k]
    return g

# ---------------------------------------------------------------- 高程
def step_heights():
    g = load_grids()
    def rows(G): return [enc2(G[i]) for i in range(G.shape[0])]
    note = ('的高程表。每行一个字符串、两个字符一个数 q（0..8463，字符表见 MapVermilion.lua 的 DEC）：\n'
            '--   谷地（H1～H4、H5.F2）高 = %.4f + q × %.8f 格；谷外的山（H5.M、H5.FAR）高 = %.4f + q × %.8f 格。行从北到南，行内从西到东。' % (TN.V0, TN.VQ, TN.R0, TN.RQ))
    C = rows(g['C']); F1 = rows(g['F1'])
    lua_rows(os.path.join(RS, 'VermilionH1.lua'), HEAD + note + '\n--   这一块：谷地 4 米一格（1001 × 1001）的第 1～500 行', C[:500])
    lua_rows(os.path.join(RS, 'VermilionH2.lua'), HEAD + note + '\n--   这一块：谷地 4 米一格的第 501～1001 行', C[500:])
    lua_rows(os.path.join(RS, 'VermilionH3.lua'), HEAD + note + '\n--   这一块：河两岸 2 米一格（东西 ±400 米、南北通长，401 × 2001）的第 1～1000 行', F1[:1000])
    lua_rows(os.path.join(RS, 'VermilionH4.lua'), HEAD + note + '\n--   这一块：河两岸 2 米一格的第 1001～2001 行', F1[1000:])
    with open(os.path.join(RS, 'VermilionH5.lua'), 'w', encoding='utf-8', newline='\n') as f:
        f.write(HEAD + note + '\n--   这一块：F2 = 镇上 2 米一格（东西 ±800 米、南北 ±400 米，801 × 401）；M = 谷外 16 米一格（±3200 米，401 × 401）；\n'
                '--   FAR = 整片山 50 米一格（±11350 米，455 × 455）\nreturn {\n')
        for k in ('F2', 'M', 'FAR'):
            f.write(k + ' = {\n')
            for r in rows(g[k]): f.write('"' + r + '",\n')
            f.write('},\n')
        f.write('}\n')
    for i in range(1, 6): print('   VermilionH%d.lua %.2f MB' % (i, os.path.getsize(os.path.join(RS, 'VermilionH%d.lua' % i)) / 1e6))

# ---------------------------------------------------------------- 地表材质
MAT_NAMES = ['Grass', 'LeafyGrass', 'Ground', 'Mud', 'Sand', 'Rock', 'Slate', 'Limestone', 'Asphalt', 'Cobblestone']
CODEX_ID = {2: 'Grass', 3: 'Slate', 6: 'Sand', 8: 'Rock', 12: 'Mud', 14: 'Ground', 16: 'Asphalt', 17: 'Cobblestone', 19: 'LeafyGrass', 21: 'Limestone'}

# 12-19 用户「地面有点粗糙」：原来整张照 codex 的 Roblox 版材质图刷——草地一整片同一个绿、田全是同一种土黄（而且它的「土」把金黄的田、
#   深色的田、黄绿的草场都算进去了，和 Blender 里那张地表图对不上）、边缘毛糙、草场里一粒粒的岩石花点。现在两张图合着用：
#   · 形状照 codex 的材质图：方方正正的田块（成片的「土」）、田之间的树篱（「密草」里的细线）、柏油路、石板广场、采石场、河床、谷边的岩壁
#   · 颜色照 Blender 的地表图（img_ground.png，就是小地图那张）：每块田是金黄的（→ Ground）、深色的（→ LeafyGrass）还是草（→ Grass），
#     照这块田在地表图上的平均色调定（田被小路、树篱隔成一块块；几块连在一起、色调杂的才逐格按糊过的色调定）；
#     田以外的草场按地表图的深浅分草 / 密草（中值滤波：成片的深绿，不是一粒粒的）；土路从地表图上认（发灰的像素）→ Sand
#   · 草场中间零星的岩石 / 板岩（连起来不到 600 平方米）并回草场；岩石和板岩之间的花点做多数表决
#   四种软地面的颜色取地表图上各自那些格子的平均色（VermilionTerrain.lua 的 T.COLORS，照这里打印出来的数抄）
def _grow(M, n):
    M = M.copy()
    for _ in range(n):
        N = M.copy(); N[1:, :] |= M[:-1, :]; N[:-1, :] |= M[1:, :]; N[:, 1:] |= M[:, :-1]; N[:, :-1] |= M[:, 1:]; M = N
    return M
def _opening(M, n): return _grow(~_grow(~M, n), n)
def _median(A, r):
    from numpy.lib.stride_tricks import sliding_window_view
    Pd = np.pad(A.astype(np.float32), r, mode='edge'); out = np.empty(A.shape, dtype=np.float32)
    for y0 in range(0, A.shape[0], 64):
        y1 = min(A.shape[0], y0 + 64)
        Wn = sliding_window_view(Pd[y0:y1 + 2 * r], (2 * r + 1, 2 * r + 1))
        out[y0:y1] = np.median(Wn.reshape(y1 - y0, A.shape[1], -1), axis=2)
    return out.astype(np.float64)
def _majority(L, K, it=1):
    for _ in range(it):
        cnt = np.zeros((K,) + L.shape, dtype=np.int16); Pd = np.pad(L, 1, mode='edge')
        for dy in range(3):
            for dx in range(3):
                Sv = Pd[dy:dy + L.shape[0], dx:dx + L.shape[1]]
                for k in range(K): cnt[k] += (Sv == k)
        cnt[L, np.arange(L.shape[0])[:, None], np.arange(L.shape[1])[None, :]] += 1      # 平手时留原来的
        L = cnt.argmax(0).astype(L.dtype)
    return L
def _components(M):
    """连通块（4 邻）：标号图（0 = 不在 M 里）、每块的格子数"""
    from collections import deque
    Hh, Ww = M.shape; lab = np.zeros(M.shape, dtype=np.int32); sizes = [0]; n = 0
    for y in range(Hh):
        for x in np.flatnonzero(M[y] & (lab[y] == 0)):
            if lab[y, x]: continue
            n += 1; lab[y, x] = n; q = deque([(y, x)]); cnt = 0
            while q:
                cy, cx = q.popleft(); cnt += 1
                for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
                    if 0 <= ny < Hh and 0 <= nx < Ww and M[ny, nx] and not lab[ny, nx]:
                        lab[ny, nx] = n; q.append((ny, nx))
            sizes.append(cnt)
    return lab, np.array(sizes)
def _drop_small(M, minc):
    lab, sizes = _components(M)
    return M & (sizes[lab] >= minc)
PAINT_TG, PAINT_TD, PAINT_STD = 22.0, -18.0, 24.0     # 田：色调高过 TG 算金黄、低过 TD 算深色；一块田里色调的标准差不超过 STD 才整块定
def mat_grid(info=None):
    """2 米一格（2000 × 2000）：行从北到南、列从西到东；值是 MAT_NAMES 的序号。"""
    from PIL import Image
    Mc = np.load(os.path.join(CACHE, 'codex_m.npy'))            # [Zidx, Xidx]，Z 往南，3200 × 3200，1.25 米
    lut = np.zeros(32, dtype=np.uint8)
    for k, nm in CODEX_ID.items(): lut[k] = MAT_NAMES.index(nm)
    c = ((np.arange(2000) + 0.5) * 2.0 / 1.25).astype(int)     # 这一格中心落在 codex 的哪一格
    G0 = lut[Mc[np.ix_(c, c)]]
    # 12-19 晚：直接沿用 codex 的 Roblox 工程——材质图回到 codex 的原样（取每格中心最近的那一格），不照地表图重刷了。
    #   想再重刷（自己转换的那一套）：环境变量 VP_REPAINT=1
    if os.environ.get('VP_REPAINT') != '1': return G0
    img = Image.open(os.path.join(CACHE, 'img_ground.png')).convert('RGB')
    assert img.size == (4096, 4096), img.size
    P4 = np.asarray(img, dtype=np.float64)
    P = np.asarray(img.resize((2000, 2000), Image.BOX), dtype=np.float64)       # 地表图缩到 2 米一格（图的左上角是西北角，同材质图）
    iG, iL, iD, iS, iR, iT = (MAT_NAMES.index(n) for n in ('Grass', 'LeafyGrass', 'Ground', 'Sand', 'Rock', 'Slate'))
    hard_rs = np.isin(G0, (iR, iT))
    small_rs = hard_rs & ~_drop_small(hard_rs, 150)             # 草场中间零星的岩石：当软地面
    soft = np.isin(G0, (iG, iL, iD)) | small_rs
    # 土路：地表图上发灰的像素（浅灰褐色；草、田的饱和度都在 0.44 以上）。一格里这种像素占一半以上算路；连起来不到 60 格的灰点不算
    mx4 = P4.max(2); sat4 = (mx4 - P4.min(2)) / np.maximum(mx4, 1)
    trk = np.asarray(Image.fromarray(((sat4 < 0.40) * 255).astype(np.uint8)).resize((2000, 2000), Image.BOX), dtype=np.float64) / 255
    track = _drop_small((trk >= 0.5) & soft, 60)
    # 色调：软地面的颜色在地表图上大致排在一根轴上（深绿 → 草绿 → 黄绿 → 金黄）；取主轴，投上去
    Pb = np.stack([_gauss(P[..., k], 1.0) for k in range(3)], axis=-1)
    X = Pb[soft & ~track]
    mu = X.mean(0)
    _, _, Vt = np.linalg.svd(X[::37] - mu, full_matrices=False)
    ax = Vt[0] * (1 if Vt[0].sum() > 0 else -1)
    t = (Pb - mu) @ ax
    # 田：codex 图上成片的「土」（开运算去掉细线）
    field = _drop_small(_opening(G0 == iD, 2) & soft, 120)
    u = (field & ~track).astype(np.float64)
    tf = _median(_gauss(t * u, 5.0) / np.maximum(_gauss(u, 5.0), 1e-6), 4)      # 逐格的：只在田里平均
    hedge0 = (G0 == iL) & ~_opening(G0 == iL, 2)
    lab, sizes = _components(field & ~(_grow(track, 1) | _grow(hedge0, 1)))     # 一块块田（小路、树篱隔开的）
    ts = _gauss(t, 2.0)
    sum_t = np.bincount(lab.ravel(), weights=ts.ravel(), minlength=len(sizes)); sum_t2 = np.bincount(lab.ravel(), weights=(ts * ts).ravel(), minlength=len(sizes))
    mean = sum_t / np.maximum(sizes, 1); std = np.sqrt(np.maximum(sum_t2 / np.maximum(sizes, 1) - mean * mean, 0))
    whole = (sizes >= 150) & (std <= PAINT_STD); whole[0] = False
    wp = whole[lab].astype(np.float64)
    gw = _gauss(wp, 1.2)
    tf = np.where((gw > 0.25) & field, _gauss(np.where(wp > 0, mean[lab], 0.0), 1.2) / np.maximum(gw, 1e-6), tf)   # 整块定的（连同它边上被挖掉的那一圈）
    tm = _median(_median(t, 4), 4)
    qm = np.quantile(tm[soft & ~field & ~track], 0.20)
    cls = np.full(G0.shape, iG, dtype=np.uint8)
    cls[tm < qm] = iL                                            # 草场：暗的地方密草
    cls[field] = iG
    cls[field & (tf >= PAINT_TG)] = iD                           # 田：金黄
    cls[field & (tf <= PAINT_TD)] = iL                           # 田：深色
    idx = np.array([iG, iL, iD]); inv = np.zeros(10, dtype=np.uint8); inv[idx] = np.arange(3)
    cls = idx[_majority(inv[cls], 3, it=2)]                      # 去毛刺
    G1 = G0.copy()
    G1[soft] = cls[soft]
    G1[_drop_small(hedge0, 30) & soft] = iL                      # 树篱
    G1[track] = iS                                               # 土路
    L2 = _majority((G0 == iT).astype(np.uint8), 2, it=2)         # 岩石 / 板岩的花点
    rs = hard_rs & ~small_rs
    G1[rs] = np.where(L2[rs] == 1, iT, iR)
    if info is not None:
        info['col'] = {nm: tuple(int(round(v)) for v in P[(G1 == i) & soft].mean(0)) for nm, i in (('Grass', iG), ('LeafyGrass', iL), ('Ground', iD), ('Sand', iS))}
        info['share'] = {nm: float((G1 == i).mean()) for i, nm in enumerate(MAT_NAMES)}
        info['whole'] = float(whole[lab].sum() / max(1, field.sum())); info['fields'] = int((sizes[1:] >= 150).sum())
        info['edge'] = float(((G1[:, 1:] != G1[:, :-1]).mean() + (G1[1:, :] != G1[:-1, :]).mean()) / 2)
        info['edge0'] = float(((G0[:, 1:] != G0[:, :-1]).mean() + (G0[1:, :] != G0[:-1, :]).mean()) / 2)
    return G1

def step_mat():
    info = {}
    M = mat_grid(info)
    if 'fields' in info:      # 照地表图重刷过的（VP_REPAINT=1）
        print('   田 %d 块（整块定色的占 %.0f%%）；相邻两格材质不同的比例 %.3f（codex 原图 %.3f）' % (info['fields'], info['whole'] * 100, info['edge'], info['edge0']))
        print('   各种材质：' + '、'.join('%s %.1f%%' % (n, info['share'][n] * 100) for n in MAT_NAMES))
        print('   地表图上的平均色（抄到 VermilionTerrain.lua 的 T.COLORS）：' + '、'.join('%s = { %d, %d, %d }' % ((n,) + info['col'][n]) for n in ('Grass', 'LeafyGrass', 'Ground', 'Sand')))
    else:
        print('   codex 的材质图原样：' + '、'.join('%s %.1f%%' % (n, float((M == i).mean()) * 100) for i, n in enumerate(MAT_NAMES)))
    rows = []; runs = 0
    for r in range(M.shape[0]):
        row = M[r]
        cut = np.flatnonzero(np.diff(row)) + 1
        starts = np.concatenate([[0], cut]); ends = np.concatenate([cut, [len(row)]])
        out = []
        for s0, e0 in zip(starts, ends):
            n = int(e0 - s0); m = int(row[s0])
            while n > 0:
                k = min(n, 846)
                out.append(m + 10 * (k - 1)); n -= k
        runs += len(out)
        rows.append(enc2(out))
    note = ('的地表材质（形状照 codex 的 Roblox 版材质图、颜色照 Blender 的地表图：见 build.py mat_grid）。2 米一格、2000 × 2000；每行一个字符串，从北到南；行内是游程：\n'
            '--   两个字符一个数 v，材质 = v % 10（' + '、'.join('%d %s' % (i, n) for i, n in enumerate(MAT_NAMES)) + '），连续 v // 10 + 1 格，从西到东')
    lua_rows(os.path.join(RS, 'VermilionMat.lua'), HEAD + note, rows)
    print('   VermilionMat.lua %.2f MB（%d 段）' % (os.path.getsize(os.path.join(RS, 'VermilionMat.lua')) / 1e6, runs))

if 'heights' in STEPS: print('高程'); step_heights()
if 'mat' in STEPS: print('材质'); step_mat()

# ---------------------------------------------------------------- 测试对数用的参考点（tools/mock/vermilion_ref.lua）
def step_ref():
    G = TN.Game(load_grids())
    rng = np.random.default_rng(20261219)
    pts = []
    def add(x, z): pts.append((x, z))
    for _ in range(1200): add(rng.uniform(-5600, 5600), rng.uniform(-5600, 5600))          # 谷地
    for _ in range(300): add(rng.uniform(-1120, 1120), rng.uniform(-5600, 5600))            # 河两岸（细表）
    for _ in range(200): add(rng.uniform(-2240, 2240), rng.uniform(-1120, 1120))            # 镇上（细表）
    for _ in range(500): add(rng.uniform(-9000, 9000), rng.uniform(-9000, 9000))            # 贴着谷的一圈
    for _ in range(600): add(rng.uniform(-31780, 31780), rng.uniform(-31780, 31780))        # 整片山
    for t in np.linspace(-5800, 5800, 60):                                                   # 接缝上
        add(5600 + rng.uniform(-150, 150), t); add(t, -5600 + rng.uniform(-150, 150)); add(1120 + rng.uniform(-3, 3), t); add(8960 + rng.uniform(-200, 30), t)
    for x, z in ((0, 0), (5600, 5600), (-5600, 5600), (5600.0, 0), (0, -5600.0), (31780, 31780), (-40000, 12), (1120, 1120), (-2240, -1120), (8960, 8960)): add(x, z)
    P = np.array(pts); h = G.terrain(P[:, 0], P[:, 1])
    with open(os.path.join(ROOT, 'tools', 'mock', 'vermilion_ref.lua'), 'w', encoding='utf-8', newline='\n') as f:
        f.write('-- 自动生成（tools/vermilion/build.py ref）：赤桥雪谷地形函数的参考点 { x, z, 高 }——Python 那份同样的算法（terrain_np.py）算的，vermilionmap.lua 拿来对数\nreturn {\n')
        for (x, z), hh in zip(pts, h): f.write('{%.4f,%.4f,%.4f},\n' % (x, z, hh))
        f.write('}\n')
    print('   vermilion_ref.lua %d 点' % len(pts))
if 'ref' in STEPS: step_ref()

# ---------------------------------------------------------------- 建筑、桥、掩体、路边的东西
def comps(P):
    """三角形汤按共用顶点分成连通块；返回每个三角形的块号"""
    n = len(P)
    key = np.round(P.reshape(-1, 3), 3)
    uniq, inv = np.unique(key, axis=0, return_inverse=True)
    inv = inv.reshape(n, 3)
    parent = np.arange(len(uniq))
    def find(a):
        r = a
        while parent[r] != r: r = parent[r]
        while parent[a] != r: parent[a], a = r, parent[a]
        return r
    for t in inv:
        a, b, c = find(t[0]), find(t[1]), find(t[2])
        m = min(a, b, c); parent[a] = m; parent[b] = m; parent[c] = m
    return np.array([find(t[0]) for t in inv])

def tri_area(P):
    return 0.5 * np.linalg.norm(np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]), axis=1)

def orient(R):
    """旋转矩阵 → Roblox 的 (rx, ry, rz)：CFrame.fromOrientation(rx, ry, rz) = Y(ry) · X(rx) · Z(rz)"""
    rx = float(np.arcsin(np.clip(-R[1, 2], -1, 1)))
    if abs(R[1, 2]) < 0.99999:
        ry = float(np.arctan2(R[0, 2], R[2, 2])); rz = float(np.arctan2(R[1, 0], R[1, 1]))
    else:
        ry = float(np.arctan2(-R[2, 0], R[0, 0])); rz = 0.0
    return rx, ry, rz

KIND_TOP = {'bridge': 'Bridges', 'town': 'Village', 'works': 'Works', 'farm': 'Farm', 'road': 'Roadside', 'cover': 'Cover', 'depot': 'Spawns'}
SHEEN = ('Metal', 'Glass')
K = 0.875     # codex 的 Roblox 版 1 米 = 3.2 格，这里 2.8

def is_bld(name, kind):
    if kind == 'town': return name.startswith('home ') or name.startswith('church ') or 'Clock tower' in name
    if kind == 'farm': return name.startswith('barn ') or name == 'C | Windmill'
    if kind == 'works': return name.startswith('work ')
    return False

def load_struct():
    return json.load(open(os.path.join(CACHE, 'struct.json'))), np.load(os.path.join(CACHE, 'struct.npz'))

def codex_parts():
    parts = json.load(open(os.path.join(CACHE, 'parts.json')))
    by = {}
    for p in parts:
        if len(p['path']) >= 2: by.setdefault((p['path'][0], p['path'][1]), []).append(p)
    return by

def colliders_for(ps, kind):
    """codex 那一件里参与碰撞的零件 → 碰撞体（格）。小的（窗、栏杆、表盘、细铁件）不要：车和炮弹碰的是墙、屋顶、墩、台。"""
    out = []
    for p in ps or []:
        if not p['cc'] or p['cls'] == 'SpawnLocation': continue
        s = np.array(p['size']) * K
        d = np.sort(s)
        if kind == 'cover' or kind == 'depot':
            if d[1] < 1.5 or d[2] < 3: continue
        elif d[1] < 5.0 or d[2] < 8 or s[0] * s[1] * s[2] < 120: continue
        if p['name'] in ('window', 'lightwindow', 'rail', 'glass'): continue
        cf = p['cf']; R = np.array(cf[3:]).reshape(3, 3)
        rx, ry, rz = orient(R)
        out.append({'sh': 1 if p['shape'] == 2 else 0, 'p': [cf[0] * K, cf[1] * K, cf[2] * K], 's': s.tolist(), 'r': [rx, ry, rz], 'name': p['name'], 'R': R})
    return out

def step_struct():
    st, A = load_struct()
    mats = json.load(open(os.path.join(CACHE, 'materials.json')))
    pal = Palette(mats); uvt = pal.uv_table(); png = pal.png()
    open(os.path.join(CACHE, 'palette.png'), 'wb').write(png)
    cx = codex_parts()
    G = TN.Game(load_grids())
    glb = {'t': Glb(), 's': Glb()}
    gmat = {k: g.material('VermilionPalette', png=png) for k, g in glb.items()}
    objs = []; poles = []; nparts = 0; ncol = 0
    for name, e in st.items():
        kind = e['kind']
        if kind == 'flag': continue            # 据点的旗杆、圈、字母牌游戏自己建（World.points）
        i = e['i']
        P = A['P%d' % i].astype(np.float64); N = A['N%d' % i].astype(np.float64); M = A['M%d' % i]
        slot = [m.split('|')[0].strip() for m in e['mats']]
        rbx = [m.split('|')[1].strip() for m in e['mats']]
        keep = np.ones(len(P), dtype=bool)
        if kind == 'road' and 'Wires' in name:
            # 电线、瓷瓶不要；电线杆（杆 + 横担）拆出来当「撞得倒的树」（flora 那一步摆），这里只留路边的里程桩
            for mi, s in enumerate(slot):
                if s in ('wire', 'glass'): keep &= M != mi
            ti = slot.index('timber'); oi = slot.index('oak')
            Pt = P[M == ti]; lt = comps(Pt)
            Po = P[M == oi]; lo = comps(Po)
            arms = []
            for l in np.unique(lo):
                Q = Po[lo == l].reshape(-1, 3); c = Q.mean(0)
                # 横担的长轴方向（水平面里）
                d = Q[:, :2] - c[:2]; w, v = np.linalg.eigh(d.T @ d)
                arms.append((c, v[:, 1]))
            for l in np.unique(lt):
                Q = Pt[lt == l].reshape(-1, 3)
                c = Q.mean(0); z0, z1 = Q[:, 2].min(), Q[:, 2].max()
                best = min(arms, key=lambda a: (a[0][0] - c[0]) ** 2 + (a[0][1] - c[1]) ** 2) if arms else None
                yaw = 0.0
                if best is not None and (best[0][0] - c[0]) ** 2 + (best[0][1] - c[1]) ** 2 < 4:
                    yaw = float(np.arctan2(best[1][1], best[1][0]))      # Blender 里横担和 +x 的夹角
                poles.append({'x': float(c[0]), 'y': float(c[1]), 'z0': float(z0), 'h': float(z1 - z0), 'yaw': yaw})
            keep &= (M != ti) & (M != oi)
        P, N, M = P[keep], N[keep], M[keep]
        if len(P) == 0: continue
        area = tri_area(P)
        one = kind in ('cover', 'depot', 'road')          # 掩体、车场、里程桩：金属件很少，并成一块
        cls = np.array([1 if (rbx[m] in SHEEN and not one) else 0 for m in M])
        # 不反光那一类用哪种 Roblox 材质：按面积最多的
        am = {}
        for m in np.unique(M[cls == 0]): am[rbx[m]] = am.get(rbx[m], 0.0) + float(area[M == m].sum())
        matA = max(am, key=am.get) if am else 'Concrete'
        if matA in ('Grass', 'Rock'): matA = 'Concrete'
        gk = 't' if kind == 'town' else 's'
        g = glb[gk]
        pidx = np.array([pal.names.index(m) for m in e['mats']])[M]
        UV = np.repeat(uvt[pidx, face_shade(P)][:, None, :], 3, axis=1)
        Pg = b2g(P); Ng = b2g_dir(N)
        o = {'n': name, 'k': kind, 'parts': [], 'col': []}
        oi_ = len(objs) + 1
        for c in (0, 1):
            sel = cls == c
            if not sel.any(): continue
            Pc, Nc, Uc = Pg[sel], Ng[sel], UV[sel]
            ext = Pc.reshape(-1, 3).max(0) - Pc.reshape(-1, 3).min(0)
            chunks = [np.ones(len(Pc), dtype=bool)]
            if len(Pc) > 16000 or max(ext[0], ext[2]) > 1000:
                cen = Pc.mean(1)
                cell = 1500.0
                gx = np.floor(cen[:, 0] / cell).astype(int); gz = np.floor(cen[:, 2] / cell).astype(int)
                chunks = [(gx == a) & (gz == b) for a, b in sorted(set(zip(gx.tolist(), gz.tolist())))]
                more = []
                for ch in chunks:                      # 还是太多：按三角形序号对半切
                    idx = np.flatnonzero(ch)
                    while len(idx) > 16000:
                        m2 = np.zeros(len(Pc), dtype=bool); m2[idx[:16000]] = True; more.append(m2); idx = idx[16000:]
                    m2 = np.zeros(len(Pc), dtype=bool); m2[idx] = True; more.append(m2)
                chunks = more
            for ci, ch in enumerate(chunks):
                V, NN, U, I = weld(Pc[ch], Nc[ch], Uc[ch])
                pn = '%s%03d%s%s' % (gk, oi_, 'ab'[c], '' if len(chunks) == 1 else str(ci))
                cen, size = g.add('B_vp%s__%s' % (gk, pn), V, NN, U, I, gmat[gk])
                o['parts'].append((gk, pn, cen, size, matA if c == 0 else 'Metal'))
                nparts += 1
        o['col'] = colliders_for(cx.get((KIND_TOP[kind], name)), kind)
        ncol += len(o['col'])
        lo, hi = Pg.reshape(-1, 3).min(0), Pg.reshape(-1, 3).max(0)
        o['lo'], o['hi'] = lo, hi
        if is_bld(name, kind) and o['col']:
            body = max(o['col'], key=lambda c: c['s'][0] * c['s'][1] * c['s'][2])
            yaw = body['r'][1]
            w, d = body['s'][0], body['s'][2]
            if body['sh'] == 1: w = d = max(body['s'][1], body['s'][2])       # 圆筒（风车）：占地按直径
            gy = min(float(G.terrain(body['p'][0], body['p'][2])), float(lo[1]) + 1.0)
            o['bld'] = [body['p'][0], gy, body['p'][2], yaw, w, float(hi[1] - gy), d]
        objs.append(o)
    for k, nm in (('t', 'vermilion_town.glb'), ('s', 'vermilion_sites.glb')):
        n, t = glb[k].save(os.path.join(MODELS, nm))
        print('   %s：%d 块、%d 个三角形、%.1f MB' % (nm, n, t, os.path.getsize(os.path.join(MODELS, nm)) / 1e6))
    json.dump(poles, open(os.path.join(CACHE, 'poles.json'), 'w'))
    # 路灯（codex 的 Roblox 版里发光的灯泡：镇上两条河边步道各 34 盏、钢桥四个角、采石场石灰窑 3 盏）：夜里点灯用（服务器 VermilionBuild）
    lamps = []
    for (top, nm), ps in sorted(cx.items()):
        for p in ps:
            if p['mat'] == 288: lamps.append((p['cf'][0] * K, p['cf'][1] * K, p['cf'][2] * K))
    lamps.sort()
    # 元数据
    def f(v, nd=2): return lua_num(float(v), nd)
    with open(os.path.join(RS, 'VermilionMeta.lua'), 'w', encoding='utf-8', newline='\n') as fo:
        fo.write(HEAD + '里摆上去的东西（建筑、三座桥、采石场、风车农庄、掩体、车场、路边的里程桩）。\n'
                 '--   objs[i] = { n 名字（同 Blender）, k 种类, p = { { 文件键, 块名, 中心 x, y, z, 大小 x, y, z, 材质 }… }：导入后 MeshPart 叫 B_vp<文件键>__<块名>，\n'
                 '--     c = { { 形状（0 方块 1 圆柱）, 中心 x, y, z, 大小 x, y, z, rx, ry, rz（CFrame.fromOrientation）}… }：看不见的碰撞体（照 codex 的 Roblox 版里参与碰撞的零件，窗、栏杆这些小件不要），\n'
                 '--     b = { x, 地面 y, z, 朝向, 宽, 高, 深 }：能炸塌的房子（Battle.lua 按它算血量、摆废墟）, lo / hi 外接盒 }\n'
                 '--   lamps = { { x, y, z }… }：路灯的灯泡在哪（夜里点灯）\n'
                 '--   坐标是游戏里的格（X 东、Y 上、Z 南）；文件键 t = models/vermilion/vermilion_town.glb，s = vermilion_sites.glb\nreturn { objs = {\n')
        for o in objs:
            fo.write('{n="%s",k="%s",p={' % (o['n'], o['k']))
            fo.write(','.join('{"%s","%s",%s,%s,%s,%s,%s,%s,"%s"}' % (gk, pn, f(c[0]), f(c[1]), f(c[2]), f(s[0]), f(s[1]), f(s[2]), m) for gk, pn, c, s, m in o['parts']))
            fo.write('},c={')
            fo.write(','.join('{%d,%s,%s,%s,%s,%s,%s,%s,%s,%s}' % (c['sh'], f(c['p'][0]), f(c['p'][1]), f(c['p'][2]), f(c['s'][0]), f(c['s'][1]), f(c['s'][2]), f(c['r'][0], 4), f(c['r'][1], 4), f(c['r'][2], 4)) for c in o['col']))
            fo.write('}')
            if 'bld' in o: fo.write(',b={%s}' % ','.join(f(v, 3 if j == 3 else 1) for j, v in enumerate(o['bld'])))
            fo.write(',lo={%s},hi={%s}},\n' % (','.join(f(v, 1) for v in o['lo']), ','.join(f(v, 1) for v in o['hi'])))
        fo.write('},\nlamps = {' + ','.join('{%s,%s,%s}' % (f(x, 1), f(y, 1), f(z, 1)) for x, y, z in lamps) + '} }\n')
    print('   路灯 %d 盏' % len(lamps))
    print('   %d 件、%d 块网格、%d 个碰撞体、能炸塌的 %d 座、电线杆 %d 根；VermilionMeta.lua %.2f MB' % (len(objs), nparts, ncol, sum(1 for o in objs if 'bld' in o), len(poles), os.path.getsize(os.path.join(RS, 'VermilionMeta.lua')) / 1e6))

if 'struct' in STEPS: print('建筑'); step_struct()

# ---------------------------------------------------------------- 树、灌木、岩石、电线杆
#   Blender 里是「点 + 大小 + 朝向」的散布表（几何节点照着摆 14 号集合里的原型）。游戏里：
#   · 谷里的每一棵都进散布表 VermilionFlora.lua（撞得倒、打得断：Map.TREES），客户端按远近画三档原型（近 / 中 / 轮廓），
#     再远的整片林子是并好的远景块（200 米一块，一棵十来个三角形）
#   · 岩石：散布表里全有；大的（服务器摆碰撞体）挡车挡弹
SPECIES = [  # (Blender 里的名字, 游戏里的键, 族)
    ('Spruce 00', 'vps00', 'conifer'), ('Spruce 01', 'vps01', 'conifer'), ('Spruce 02', 'vps02', 'conifer'), ('Spruce 03', 'vps03', 'conifer'),
    ('Larch 04', 'vpl04', 'conifer'),
    ('Maple 05', 'vpm05', 'broad'), ('Maple 06', 'vpm06', 'broad'), ('Maple 07', 'vpm07', 'broad'), ('Maple 08', 'vpm08', 'broad'), ('Maple 09', 'vpm09', 'broad'),
    ('Maple 10', 'vpm10', 'broad'), ('Maple 11', 'vpm11', 'broad'), ('Maple 12', 'vpm12', 'broad'), ('Maple 13', 'vpm13', 'broad'),
    ('Poplar 14', 'vpp14', 'poplar'), ('Poplar 15', 'vpp15', 'poplar'),
    ('Understorey 16', 'vpu16', 'bush'), ('Understorey 17', 'vpu17', 'bush'), ('Understorey 18', 'vpu18', 'bush'),
    ('Forest edge 19', 'vpe19', 'conifer'), ('Forest edge 20', 'vpe20', 'conifer'), ('Forest edge 21', 'vpe21', 'conifer'),
]
TCELL = 64          # 散布表的格子（格）：同 Map.TREE_CELL、Flora.CELL
FTILE = 560.0       # 远景块 200 米
SINK = 0.49 * S     # 树根埋在地面下多少（Blender 里平均 0.49 米）

def load_lib():
    return json.load(open(os.path.join(CACHE, 'lib.json'))), np.load(os.path.join(CACHE, 'lib.npz'))

def scat(name):
    a = np.load(os.path.join(CACHE, 'scat_' + name.replace(' ', '_') + '.npy')).astype(np.float64)
    return a        # x, y, z, sx, sy, sz, rx, ry, rz（Blender）

def rot_b(rx, ry, rz):
    """Blender 的 XYZ 欧拉角 → 旋转矩阵（先绕 X、再 Y、再 Z）"""
    cx, sx, cy, sy, cz, sz = np.cos(rx), np.sin(rx), np.cos(ry), np.sin(ry), np.cos(rz), np.sin(rz)
    Rx = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]]); Ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]); Rz = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
    return Rz @ Ry @ Rx
A_BG = np.array([[1.0, 0, 0], [0, 0, 1], [0, -1, 0]])      # Blender → 游戏的坐标轴

# ---- 树的各档：留一部分叶片、放大补回面积（12-19 用户「还是不如 codex 做的那个 blender」）
#   codex 的树是一千多片互不相连的小叶片拼的。原来各档用 Blender 的「减面」修改器出：叶片一片片塌掉，1300 片那档只剩两成六的叶面积，
#   树又稀又暗；再远用的是 codex 给编辑窗口占位的圆锥 / 八面体。改成：随机留一部分叶片（在树冠里匀着留），每片绕自己的中心放大，
#   总的叶面积照比例补回来——树冠的体积、轮廓、几种叶色的比例都还在。树干：粗的枝干留着，细枝不要；最远的两档换成一根三棱柱
#   各族的四档（细的那档就是原模型）：中（一棵棵画，620 格以内）、远（一棵棵画的轮廓档，980 格以内）、远景林块细的、远景林块粗的
TREE_LEVELS = {
    'broad': [dict(leaf_tris=1100, area_keep=0.5, wood_tris=150, core=dict(k=0.84)),
              dict(leaf_tris=260, area_keep=0.32, trunk=True, core=dict(k=0.9, na=7, rings=(0.1, 0.34, 0.6, 0.84))),
              dict(env=True, na=6, rings=(0.14, 0.5, 0.82), trunk=True), dict(env=True, na=5, rings=(0.2, 0.68), bottom=False)],
    'poplar': [dict(leaf_tris=1100, area_keep=0.5, wood_tris=150, core=dict(k=0.84, na=6)),
               dict(leaf_tris=240, area_keep=0.32, trunk=True, core=dict(k=0.9, na=6, rings=(0.08, 0.3, 0.55, 0.8))),
               dict(env=True, na=5, rings=(0.1, 0.4, 0.75), trunk=True), dict(env=True, na=4, rings=(0.15, 0.6), bottom=False)],
    'conifer': [dict(leaf_tris=800, area_keep=0.7, wood_tris=120, core=dict(k=0.7, na=6, rings=(0.05, 0.35, 0.7))),
                dict(leaf_tris=150, area_keep=0.6, trunk=True, round_n=0.35, by_tri=True, core=dict(k=0.8, na=5, rings=(0.05, 0.4, 0.75))),
                dict(env=True, na=5, rings=(0.04, 0.36, 0.7), bottom=False), dict(env=True, na=5, rings=(0.06,), bottom=False)],
    'bush': [dict(leaf_tris=300, area_keep=0.6, wood_tris=30, core=dict(k=0.85, na=6, rings=(0.2, 0.55, 0.85))),
             dict(env=True, na=6, rings=(0.15, 0.5, 0.82), bottom=False),
             dict(env=True, na=4, rings=(0.2, 0.65), bottom=False), dict(env=True, na=4, rings=(0.35,), bottom=False)],
}
def tree_level(P, N, M, mnames, seed, lv):
    """照 TREE_LEVELS 的一档出模型。core：留叶片的档里面再垫一个缩小了的树冠外壳（实心的底子：叶片少了也不透，不用把每片放得很大）"""
    lv = dict(lv)
    if lv.pop('env', False): return envelope_tree(P, N, M, mnames, seed=seed, **lv)
    core = lv.pop('core', None)
    Pp, Np, Mp = prune_tree(P, N, M, mnames, seed=seed, **lv)
    if core:
        Pc, Nc, Mc = envelope_tree(P, N, M, mnames, seed=seed, na=core.get('na', 7), rings=core.get('rings', (0.1, 0.32, 0.56, 0.8)), lumpy=0.1)
        leafm = np.array([m.split('|')[1].strip() == 'Grass' for m in mnames])
        lp = np.asarray(P, dtype=np.float64)[leafm[np.asarray(M)]].reshape(-1, 3)
        cc = (lp.min(0) + lp.max(0)) / 2
        Pc = cc + (Pc - cc) * core.get('k', 0.84)
        Pp, Np, Mp = np.concatenate([Pp, Pc]), np.concatenate([Np, Nc]), np.concatenate([Mp, Mc])
    return Pp, Np, Mp
def _tri_components(P):
    """三角形 (T, 3, 3) → 每个三角形在第几个连通块（共用顶点的算一块，顶点对到 0.1 毫米）"""
    T = len(P)
    _, inv = np.unique(np.round(P.reshape(-1, 3) * 1e4).astype(np.int64), axis=0, return_inverse=True)
    inv = inv.reshape(T, 3)
    lab = np.arange(int(inv.max()) + 1)
    while True:
        m = lab[inv].min(axis=1)
        new = lab.copy()
        for k in range(3): np.minimum.at(new, inv[:, k], m)
        new = new[new]
        if (new == lab).all(): break
        lab = new
    _, comp = np.unique(lab[inv[:, 0]], return_inverse=True)
    return comp
def _morton(Q):
    """点 (n, 3)（0..1）→ 莫顿码（每维 10 位）：照它排，空间上挨着的排在一起"""
    q = np.clip((Q * 1023).astype(np.int64), 0, 1023)
    def spread(v):
        v = (v | (v << 16)) & 0x030000FF; v = (v | (v << 8)) & 0x0300F00F; v = (v | (v << 4)) & 0x030C30C3; v = (v | (v << 2)) & 0x09249249
        return v
    return spread(q[:, 0]) | (spread(q[:, 1]) << 1) | (spread(q[:, 2]) << 2)
def prune_tree(P, N, M, mnames, leaf_tris, area_keep, seed, wood_tris=0, trunk=False, round_n=0.0, by_tri=False):
    """P / N (T, 3, 3)、M (T,) 材质序号、mnames 材质名。留大约 leaf_tris 片叶子的三角形，叶面积补到原来的 area_keep 倍；
    wood_tris：枝干留多少片（从大的留起）；trunk：枝干换成一根三棱柱；round_n：叶片的法线往「从树冠中心朝外」掺多少（远处的档：受光面成片）。
    返回 P, N, M（同样的形状）"""
    P = np.asarray(P, dtype=np.float64); N = np.asarray(N, dtype=np.float64); M = np.asarray(M)
    comp = _tri_components(P); nc = int(comp.max()) + 1
    leafm = np.array([m.split('|')[1].strip() == 'Grass' for m in mnames])
    tl = leafm[M]
    ar = tri_area(P)
    ct = np.bincount(comp, minlength=nc); cl = np.bincount(comp, weights=tl.astype(np.float64), minlength=nc) > 0.5 * ct
    ca = np.bincount(comp, weights=ar, minlength=nc)
    tc = P.mean(axis=1)
    cc = np.stack([np.bincount(comp, weights=ar * tc[:, k], minlength=nc) for k in range(3)], axis=1) / np.maximum(ca, 1e-12)[:, None]
    lp = P[tl].reshape(-1, 3)
    lo, hi = lp.min(0), lp.max(0); crown_c = (lo + hi) / 2; crown_r = float(np.max(hi - lo)) / 2
    rng = np.random.default_rng(1000 + seed)
    out_P, out_N, out_M = [], [], []
    # 叶片：片数多的档整片整片地留（叶片的样子还在）；片数少的档一个三角形一个三角形地留（照面积匀着挑，数得准）
    ids = np.flatnonzero(cl)
    total = float(ca[ids].sum())
    if by_tri:
        ti = np.flatnonzero(tl)
        ti = ti[np.argsort(_morton((tc[ti] - lo) / np.maximum(hi - lo, 1e-9)), kind='stable')]
        cum = np.cumsum(ar[ti]); n = int(min(max(1, leaf_tris), len(ti)))
        at = (np.arange(n) + rng.random(n)) * (cum[-1] / n)
        pick = np.unique(ti[np.minimum(np.searchsorted(cum, at), len(ti) - 1)])
        kept = float(ar[pick].sum())
        sc = float(np.sqrt(max(total * area_keep, 1e-9) / max(kept, 1e-9)))
        Pk, Nk, Mk, ck = _reg_cards(P[pick], 1.0, rng), N[pick].copy(), M[pick], tc[pick]
        fn = np.cross(Pk[:, 1] - Pk[:, 0], Pk[:, 2] - Pk[:, 0]); fn /= np.maximum(np.linalg.norm(fn, axis=1, keepdims=True), 1e-12)
        Nk = np.repeat(fn[:, None, :], 3, axis=1)
        half = np.sqrt(ar[pick]) * sc
    else:
        avg = float(ct[ids].mean())
        nkeep = int(np.clip(round(leaf_tris / avg), 1, len(ids)))
        order = ids[np.argsort(_morton((cc[ids] - lo) / np.maximum(hi - lo, 1e-9)), kind='stable')]
        pick = np.unique(order[np.minimum((np.arange(nkeep) + rng.random(nkeep)) * (len(order) / nkeep), len(order) - 1).astype(int)])
        kept = float(ca[pick].sum())
        sc = float(np.sqrt(max(total * area_keep, 1e-9) / max(kept, 1e-9)))
        keepc = np.zeros(nc, dtype=bool); keepc[pick] = True
        sel = keepc[comp]
        Pk, Nk, Mk, ck = P[sel], N[sel].copy(), M[sel], cc[comp[sel]]
        half = np.sqrt(ca[comp[sel]] / np.maximum(ct[comp[sel]], 1)) * sc      # 这一片放大以后大概多大
    # 放大以后伸出树冠太多的往里收：中心朝树冠中心挪一点
    pull = np.clip(1.0 - 0.55 * half / max(crown_r, 1e-9), 0.35, 1.0)
    ck2 = crown_c + (ck - crown_c) * pull[:, None]
    Pk = ck2[:, None, :] + (Pk - ck[:, None, :]) * sc
    if round_n > 0:
        out = Pk - crown_c; out /= np.maximum(np.linalg.norm(out, axis=2, keepdims=True), 1e-9)
        Nk = Nk * (1 - round_n) + out * round_n; Nk /= np.maximum(np.linalg.norm(Nk, axis=2, keepdims=True), 1e-9)
    out_P.append(Pk); out_N.append(Nk); out_M.append(Mk)
    # 枝干
    wid = np.flatnonzero(~cl)
    if len(wid):
        if trunk:
            wp = P[~tl].reshape(-1, 3)
            z0 = float(wp[:, 2].min()); z1 = float(crown_c[2])
            low = wp[wp[:, 2] < z0 + 0.3 * (z1 - z0)]
            ax = low[:, :2].mean(0); r0 = float(np.median(np.linalg.norm(low[:, :2] - ax, axis=1))) * 1.15
            ang = rng.random() * 2 * np.pi + np.arange(3) * 2 * np.pi / 3
            b = np.stack([ax[0] + r0 * np.cos(ang), ax[1] + r0 * np.sin(ang), np.full(3, z0)], axis=1)
            t = np.stack([ax[0] + 0.6 * r0 * np.cos(ang), ax[1] + 0.6 * r0 * np.sin(ang), np.full(3, z1)], axis=1)
            tp, tn = [], []
            for i in range(3):
                j = (i + 1) % 3
                n1 = np.cross(b[j] - b[i], t[i] - b[i]); n1 /= max(np.linalg.norm(n1), 1e-12)
                tp += [[b[i], b[j], t[j]], [b[i], t[j], t[i]]]; tn += [[n1, n1, n1], [n1, n1, n1]]
            wm = int(np.bincount(M[~tl]).argmax())
            out_P.append(np.array(tp)); out_N.append(np.array(tn)); out_M.append(np.full(6, wm, dtype=M.dtype))
        elif wood_tris > 0:
            wo = wid[np.argsort(-ca[wid], kind='stable')]
            cum = np.cumsum(ct[wo]); take = wo[:max(1, int(np.searchsorted(cum, wood_tris, side='right')))]
            kw = np.zeros(nc, dtype=bool); kw[take] = True
            selw = kw[comp]
            out_P.append(P[selw]); out_N.append(N[selw]); out_M.append(M[selw])
    return np.concatenate(out_P), np.concatenate(out_N), np.concatenate(out_M)

def _reg_cards(Pk, sc, rng):
    """挑出来的三角形换成同样朝向、面积放大 sc² 倍的规整三角形（等边的，绕法线随机转一下）——细长的叶片直接放大会变成一根根刺"""
    a = tri_area(Pk) * sc * sc
    c = Pk.mean(axis=1)
    n = np.cross(Pk[:, 1] - Pk[:, 0], Pk[:, 2] - Pk[:, 0]); n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    u = Pk[:, 0] - c; u -= n * (u * n).sum(axis=1, keepdims=True); u /= np.maximum(np.linalg.norm(u, axis=1, keepdims=True), 1e-12)
    v = np.cross(n, u)
    r = np.sqrt(a * 4 / (3 * np.sqrt(3)))          # 等边三角形：面积 = 3√3/4 · r²（r 外接圆半径）
    th = rng.random(len(Pk)) * 2 * np.pi
    out = np.empty_like(Pk)
    for k in range(3):
        ang = th + k * 2 * np.pi / 3
        out[:, k] = c + (u * np.cos(ang)[:, None] + v * np.sin(ang)[:, None]) * r[:, None]
    return out
def envelope_tree(P, N, M, mnames, na, rings, seed, bottom=True, trunk=False, pct=82, indexed=False, lumpy=0.14, njit=0.0):
    """树冠的外壳：绕树干的轴，na 个方位 × 几圈（rings：每圈在树冠高度的几成处），每个角上的半径取那一带叶片离轴距离的 pct 分位——
    树冠往哪边鼓、哪边瘪都照原模型。顶上收到一点；bottom 底下也收到一点。每片的叶色照那一带叶片里各种叶色的面积比例随机给。
    远景林块用（一棵二三十片；片是平的，受光面成片，像 codex 远处那一团团的树冠）。返回 P, N, M"""
    P = np.asarray(P, dtype=np.float64); M = np.asarray(M)
    leafm = np.array([m.split('|')[1].strip() == 'Grass' for m in mnames])
    tl = leafm[M]
    Pl, Ml = P[tl], M[tl]; ar = tri_area(Pl); tc = Pl.mean(axis=1)
    pts = np.concatenate([Pl.reshape(-1, 3), tc]); w = np.concatenate([np.repeat(ar / 3, 3), ar])
    ax = (tc[:, :2] * ar[:, None]).sum(0) / ar.sum()
    zs = np.sort(pts[:, 2]); z0, z1 = float(zs[int(0.02 * (len(zs) - 1))]), float(zs[-1])
    rng = np.random.default_rng(2000 + seed)
    d = pts[:, :2] - ax; rad = np.linalg.norm(d, axis=1); az = np.arctan2(d[:, 1], d[:, 0])
    a0 = rng.random() * 2 * np.pi
    V = []
    bh = (z1 - z0) / (len(rings) + 1) * 0.75
    for k, t in enumerate(rings):
        zk = z0 + (z1 - z0) * t
        inb = np.abs(pts[:, 2] - zk) < bh
        rb = float(np.percentile(rad[inb], pct)) if inb.sum() > 8 else float(np.percentile(rad, 50))
        for a in range(na):
            th = a0 + (a + (0.5 if k % 2 else 0.0)) * 2 * np.pi / na        # 隔一圈错开半格
            da = np.abs((az - th + np.pi) % (2 * np.pi) - np.pi)
            sel = inb & (da < np.pi / na)
            r = float(np.percentile(rad[sel], pct)) if sel.sum() > 5 else rb
            r = (0.8 * r + 0.2 * rb) * (1 + lumpy * (rng.random() - 0.5) * 2)      # 往哪边鼓照原模型，再随机鼓瘪一点（不是一个光溜溜的蛋）
            V.append((ax[0] + r * np.cos(th), ax[1] + r * np.sin(th), zk + (rng.random() - 0.5) * 2 * lumpy * bh * 0.6))
    V = np.array(V); nr = len(rings)
    top = np.array([ax[0], ax[1], z1]); bot = np.array([ax[0], ax[1], z0])
    if indexed:
        # 共用顶点的版本（远景林块用：一块里几百棵树并在一起，平面着色的话每个三角形三个顶点都不共用，文件和显存都是六倍）：
        #   顶点 = 各圈的角 + 顶 +（底），法线取相邻几片的平均；整棵树冠一个叶色（调用的人照 leaf_w 的比例一棵棵挑）。树干另外三上三下六个顶点
        VV = [v for v in V] + [top] + ([bot] if bottom else [])
        it, ib = nr * na, nr * na + 1
        FI = []
        for k in range(nr - 1):
            for a in range(na):
                i0, i1 = k * na + a, k * na + (a + 1) % na
                j0, j1 = (k + 1) * na + a, (k + 1) * na + (a + 1) % na
                if k % 2 == 0: FI += [(i0, i1, j0), (i1, j1, j0)]
                else: FI += [(i0, i1, j1), (i0, j1, j0)]
        for a in range(na):
            FI.append(((nr - 1) * na + a, (nr - 1) * na + (a + 1) % na, it))
            if bottom: FI.append(((a + 1) % na, a, ib))
        VV = np.array(VV); FI = np.array(FI)
        fn = np.cross(VV[FI[:, 1]] - VV[FI[:, 0]], VV[FI[:, 2]] - VV[FI[:, 0]])
        fc = VV[FI].mean(axis=1); outd = fc - np.array([ax[0], ax[1], (z0 + z1) / 2])
        flip = (fn * outd).sum(axis=1) < 0
        FI[flip] = FI[flip][:, ::-1]; fn[flip] = -fn[flip]
        VN = np.zeros_like(VV)
        for k in range(3): np.add.at(VN, FI[:, k], fn)
        VN /= np.maximum(np.linalg.norm(VN, axis=1, keepdims=True), 1e-12)
        if njit > 0:      # 法线随机歪一点：共用顶点是平滑着色的，歪了以后明暗一块一块的，像一片片叶丛，不像一个气球
            VN = VN + (rng.random(VN.shape) - 0.5) * 2 * njit; VN /= np.maximum(np.linalg.norm(VN, axis=1, keepdims=True), 1e-12)
        isw = np.zeros(len(VV), dtype=bool)
        if trunk and (~tl).any():
            wp = P[~tl].reshape(-1, 3)
            zb = float(wp[:, 2].min()); zt = z0 + (z1 - z0) * rings[0]
            if zt - zb > 0.04 * (z1 - zb):
                low = wp[wp[:, 2] < zb + 0.3 * (zt - zb) + 1e-6]
                tax = low[:, :2].mean(0); r0 = float(np.median(np.linalg.norm(low[:, :2] - tax, axis=1))) * 1.15
                ang = rng.random() * 2 * np.pi + np.arange(3) * 2 * np.pi / 3
                b = np.stack([tax[0] + r0 * np.cos(ang), tax[1] + r0 * np.sin(ang), np.full(3, zb)], axis=1)
                t = np.stack([ax[0] + 0.7 * r0 * np.cos(ang), ax[1] + 0.7 * r0 * np.sin(ang), np.full(3, zt)], axis=1)
                n0 = len(VV)
                nn = np.stack([np.cos(ang), np.sin(ang), np.zeros(3)], axis=1)
                VV = np.concatenate([VV, b, t]); VN = np.concatenate([VN, nn, nn]); isw = np.concatenate([isw, np.ones(6, dtype=bool)])
                tf = []
                for i in range(3):
                    j = (i + 1) % 3
                    tf += [(n0 + i, n0 + j, n0 + 3 + j), (n0 + i, n0 + 3 + j, n0 + 3 + i)]
                FI = np.concatenate([FI, np.array(tf)])
        lm = np.unique(Ml); lw = np.array([ar[Ml == m].sum() for m in lm]); lw = lw / lw.sum()
        wm = int(np.bincount(M[~tl]).argmax()) if (~tl).any() else int(lm[0])
        return dict(V=VV, N=VN, F=FI, wood=isw, leaf_m=lm, leaf_w=lw, wood_m=wm)
    F = []
    for k in range(nr - 1):
        for a in range(na):
            i0, i1 = k * na + a, k * na + (a + 1) % na
            j0, j1 = (k + 1) * na + a, (k + 1) * na + (a + 1) % na
            if k % 2 == 0: F += [(V[i0], V[i1], V[j0]), (V[i1], V[j1], V[j0])]
            else: F += [(V[i0], V[i1], V[j1]), (V[i0], V[j1], V[j0])]
    for a in range(na):
        F.append((V[(nr - 1) * na + a], V[(nr - 1) * na + (a + 1) % na], top))
        if bottom: F.append((V[(a + 1) % na], V[a], bot))
    Pk = np.array(F)
    n = np.cross(Pk[:, 1] - Pk[:, 0], Pk[:, 2] - Pk[:, 0]); n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    # 朝外：法线和「从轴上那一高度的点指向片中心」同向
    fc = Pk.mean(axis=1); outd = fc - np.array([ax[0], ax[1], 0.0]); outd[:, 2] = fc[:, 2] - (z0 + z1) / 2
    flip = (n * outd).sum(axis=1) < 0
    Pk[flip] = Pk[flip][:, ::-1]; n[flip] = -n[flip]
    Nk = np.repeat(n[:, None, :], 3, axis=1)
    # 叶色：离这一片最近的那些叶片里，各种叶色的面积比例
    lm = np.unique(Ml); Mk = np.empty(len(Pk), dtype=M.dtype)
    for i in range(len(Pk)):
        dd = np.linalg.norm(tc - fc[i], axis=1)
        near = np.argsort(dd)[:max(12, len(tc) // 40)]
        wts = np.array([ar[near][Ml[near] == m].sum() for m in lm]); wts = wts / wts.sum()
        Mk[i] = lm[int(np.searchsorted(np.cumsum(wts), rng.random()))] if len(lm) > 1 else lm[0]
    outP, outN, outM = [Pk], [Nk], [Mk]
    if trunk and (~tl).any():
        wp = P[~tl].reshape(-1, 3)
        zb = float(wp[:, 2].min()); zt = z0 + (z1 - z0) * rings[0]
        if zt - zb > 0.04 * (z1 - zb):
            low = wp[wp[:, 2] < zb + 0.3 * (zt - zb) + 1e-6]
            tax = low[:, :2].mean(0); r0 = float(np.median(np.linalg.norm(low[:, :2] - tax, axis=1))) * 1.15
            ang = rng.random() * 2 * np.pi + np.arange(3) * 2 * np.pi / 3
            b = np.stack([tax[0] + r0 * np.cos(ang), tax[1] + r0 * np.sin(ang), np.full(3, zb)], axis=1)
            t = np.stack([ax[0] + 0.7 * r0 * np.cos(ang), ax[1] + 0.7 * r0 * np.sin(ang), np.full(3, zt)], axis=1)
            tp, tn = [], []
            for i in range(3):
                j = (i + 1) % 3
                n1 = np.cross(b[j] - b[i], t[i] - b[i]); n1 /= max(np.linalg.norm(n1), 1e-12)
                tp += [[b[i], b[j], t[j]], [b[i], t[j], t[i]]]; tn += [[n1, n1, n1], [n1, n1, n1]]
            wm = int(np.bincount(M[~tl]).argmax())
            outP.append(np.array(tp)); outN.append(np.array(tn)); outM.append(np.full(6, wm, dtype=M.dtype))
    return np.concatenate(outP), np.concatenate(outN), np.concatenate(outM)

def cone(n=6, skirt=0.2, tiers=1):
    """针叶树的远景：n 边的锥（底在 skirt 高处），单位大小（高 1、底半径 0.5）；返回三角形和法线"""
    P = []; N = []
    for t in range(tiers):
        z0 = skirt + (1 - skirt) * t / tiers * 0.75; z1 = skirt + (1 - skirt) * (t + 1) / tiers if tiers == 1 else min(1.0, z0 + (1 - skirt) * 0.62)
        r = 0.5 * (1 - 0.45 * t / max(1, tiers))
        for i in range(n):
            a0, a1 = 2 * np.pi * i / n, 2 * np.pi * (i + 1) / n
            p0 = np.array([r * np.cos(a0), r * np.sin(a0), z0]); p1 = np.array([r * np.cos(a1), r * np.sin(a1), z0]); p2 = np.array([0, 0, z1])
            P.append([p0, p1, p2])
            sl = r / (z1 - z0)
            n0 = np.array([np.cos(a0), np.sin(a0), sl]); n1 = np.array([np.cos(a1), np.sin(a1), sl]); nm = np.array([np.cos((a0 + a1) / 2), np.sin((a0 + a1) / 2), sl])
            N.append([n0 / np.linalg.norm(n0), n1 / np.linalg.norm(n1), nm / np.linalg.norm(nm)])
    return np.array(P), np.array(N)

def blob(n=6, z0=0.22, zm=0.6, top=1.0, r=0.5):
    """阔叶树的远景：n 边的双锥（腰在 zm 高处）"""
    P = []; N = []
    for i in range(n):
        a0, a1 = 2 * np.pi * i / n, 2 * np.pi * (i + 1) / n
        e0 = np.array([r * np.cos(a0), r * np.sin(a0), zm]); e1 = np.array([r * np.cos(a1), r * np.sin(a1), zm])
        for apex, flip in ((np.array([0, 0, top]), False), (np.array([0, 0, z0]), True)):
            tri = [e0, e1, apex] if not flip else [e1, e0, apex]
            P.append(tri)
            nn = []
            for p in tri:
                v = p - np.array([0, 0, zm]); v = v / max(np.linalg.norm(v), 1e-9) if np.linalg.norm(v) > 1e-9 else np.array([0, 0, 1.0])
                nn.append(v)
            N.append(nn)
    return np.array(P), np.array(N)

def octa():
    """岩石的远景：八面体（单位大小，半径 0.5）"""
    v = [np.array(p) * 0.5 for p in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1))]
    F = [(0, 2, 4), (2, 1, 4), (1, 3, 4), (3, 0, 4), (2, 0, 5), (1, 2, 5), (3, 1, 5), (0, 3, 5)]
    P = np.array([[v[a], v[b], v[c]] for a, b, c in F])
    n = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]); n /= np.linalg.norm(n, axis=1, keepdims=True)
    return P, np.repeat(n[:, None, :], 3, axis=1)

def step_flora():
    lib, L = load_lib()
    mats = json.load(open(os.path.join(CACHE, 'materials.json')))
    pal = Palette(mats); uvt = pal.uv_table(); png = pal.png()
    G = TN.Game(load_grids())
    g = Glb(); gm = g.material('VermilionPalette', png=png, double=True)
    def tris(name): 
        e = lib[name]; i = e['i']
        return L['P%d' % i].astype(np.float64), L['N%d' % i].astype(np.float64), L['M%d' % i], e['mats']
    spec = []
    protos = {}      # 键 → { c, s, tris }
    def add_proto(key, P, N, M, mnames, scale, seed):
        Pb = P * np.array(scale)
        Nb = N / np.array(scale); Nb /= np.maximum(np.linalg.norm(Nb, axis=2, keepdims=True), 1e-12)
        pidx = np.array([pal.names.index(m) for m in mnames])[M]
        UV = np.repeat(uvt[pidx, face_shade(Pb * 3.0, seed)][:, None, :], 3, axis=1)
        V, NN, U, I = weld(b2g(Pb), b2g_dir(Nb), UV)
        c, s = g.add('N_%s__Body' % key, V, NN, U, I, gm)
        protos[key] = {'c': c, 's': s, 'tris': len(I)}
    # ---- 树、灌木
    block_models = {}    # 种的序号 → [远景林块细的那档, 粗的那档]：每档 (P 游戏坐标、相对树根、标准大小, N, 调色板里第几种材质, 深浅)
    for si, (bname, key, fam) in enumerate(SPECIES):
        a = scat(bname)
        SX, SZ = float(a[:, 3].mean()), float(a[:, 5].mean())
        # 近处：codex 的原模型，一片不减。中、远、远景林块两档：照 TREE_LEVELS 留叶片 / 出树冠外壳（见 prune_tree、envelope_tree）
        Pf, Nf, Mf, mnf = tris(bname)
        add_proto(key, Pf, Nf, Mf, mnf, (SX, SX, SZ), si)
        lv = TREE_LEVELS[fam]
        P2, N2, M2 = tree_level(Pf, Nf, Mf, mnf, si, lv[0])
        add_proto(key + '_m', P2, N2, M2, mnf, (SX, SX, SZ), si)
        P3, N3, M3 = tree_level(Pf, Nf, Mf, mnf, si, lv[1])
        add_proto(key + '_p', P3, N3, M3, mnf, (SX, SX, SZ), si)
        bm = []
        for l4 in lv[2:4]:
            l4 = dict(l4); l4.pop('env')
            e = envelope_tree(Pf, Nf, Mf, mnf, seed=si, indexed=True, njit=0.75, lumpy=0.2, **l4)
            sc3 = np.array([SX, SX, SZ])
            Nb = e['N'] / sc3; Nb /= np.maximum(np.linalg.norm(Nb, axis=1, keepdims=True), 1e-12)
            bm.append(dict(V=b2g(e['V'] * sc3), N=b2g_dir(Nb), F=e['F'], wood=e['wood'], leaf_p=np.array([pal.names.index(mnf[m]) for m in e['leaf_m']]), leaf_w=e['leaf_w'],
                           wood_p=pal.names.index(mnf[e['wood_m']])))
        block_models[si] = bm
        leaf = [m for m in mnf if m.split('|')[1].strip() == 'Grass']
        ar = tri_area(Pf); la = {m: float(ar[Mf == mnf.index(m)].sum()) for m in leaf}
        leaf.sort(key=lambda m: -la[m])
        ext = (Pf.reshape(-1, 3).max(0) - Pf.reshape(-1, 3).min(0)) * np.array([SX, SX, SZ])
        spec.append({'key': key, 'fam': fam, 'name': bname, 'SX': SX, 'SZ': SZ, 'h': float(Pf[..., 2].max() * SZ * S), 'w': float(max(ext[0], ext[1]) * S), 'leaf': leaf[0], 'n': len(a)})
    # ---- 岩石（8 种，单位大小）
    for i in range(8):
        P, N, M, mn = tris('Dolomite %02d' % i)
        add_proto('vprk%d' % i, P, N, M, mn, (1.0, 1.0, 1.0), 40 + i)
    # ---- 电线杆（一根杆 + 横担，照采到的尺寸现搭：杆 0.32 米粗、10.7 米高，横担 3.4 米）
    poles = json.load(open(os.path.join(CACHE, 'poles.json')))
    def box(lo, hi):
        x0, y0, z0 = lo; x1, y1, z1 = hi
        c = [np.array(p, dtype=np.float64) for p in ((x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0), (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1))]
        F = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
        P = []; N = []
        for a, b, cc, d in F:
            n = np.cross(c[b] - c[a], c[cc] - c[a]); n /= np.linalg.norm(n)
            P += [[c[a], c[b], c[cc]], [c[a], c[cc], c[d]]]; N += [[n, n, n], [n, n, n]]
        return np.array(P), np.array(N)
    PH = float(np.median([p['h'] for p in poles])) if poles else 10.7
    Pp, Np = box((-0.16, -0.16, 0), (0.16, 0.16, PH)); Pa, Na = box((-1.7, -0.09, PH - 1.25), (1.7, 0.09, PH - 0.97))
    Pi = []; Ni = []
    for dx in (-1.3, 0.0, 1.3):
        a, b = box((dx - 0.09, -0.09, PH - 0.97), (dx + 0.09, 0.09, PH - 0.6)); Pi.append(a); Ni.append(b)
    Pq = np.concatenate([Pp, Pa] + Pi); Nq = np.concatenate([Np, Na] + Ni)
    Mq = np.concatenate([np.zeros(len(Pp), dtype=int), np.ones(len(Pa), dtype=int), np.full(sum(len(x) for x in Pi), 2, dtype=int)])
    add_proto('vppole', Pq, Nq, Mq, ['timber  |  WoodPlanks', 'oak  |  WoodPlanks', 'glass  |  Glass'], (1, 1, 1), 77)
    spec.append({'key': 'vppole', 'fam': 'pole', 'name': 'Telegraph pole', 'SX': 1.0, 'SZ': 1.0, 'h': PH * S, 'w': 3.4 * S, 'leaf': 'timber  |  WoodPlanks', 'n': len(poles)})
    n, t = g.save(os.path.join(MODELS, 'vermilion_flora.glb'))
    print('   vermilion_flora.glb：%d 块、%d 个三角形、%.1f MB' % (n, t, os.path.getsize(os.path.join(MODELS, 'vermilion_flora.glb')) / 1e6))

    # ---- 散布表：谷里的树（每 64 格一格，一行一个字符串）
    recs = []        # (cz, cx, 记录 dict)
    far_trees = []   # 远景块用：(X, 树根的高, Z, 宽的倍数, 高的倍数, 朝向, 族, 种的序号)
    for si, (bname, key, fam) in enumerate(SPECIES):
        a = scat(bname); sp = spec[si]
        X = a[:, 0] * S; Z = -a[:, 1] * S
        inside = (np.abs(X) < 5600) & (np.abs(Z) < 5600)
        fx = a[:, 3] / sp['SX']; fy = a[:, 5] / sp['SZ']
        yaw = a[:, 8]                       # Blender 里绕 z 转；游戏里绕 Y 转同一个角（A·Rz(θ)·A⁻¹ = Ry(θ)）
        Yg = G.terrain(X, Z)
        for j in range(len(a)):
            yb = Yg[j] - SINK if inside[j] else a[j, 2] * S
            far_trees.append((X[j], yb, Z[j], fx[j], fy[j], yaw[j], fam, si))
            if inside[j]:
                recs.append((int(np.floor(Z[j] / TCELL)), int(np.floor(X[j] / TCELL)), X[j], Z[j], si, fx[j], fy[j], yaw[j] % (2 * np.pi)))
    pi_ = len(SPECIES)
    for p in poles:
        X = p['x'] * S; Z = -p['y'] * S
        if abs(X) < 5600 and abs(Z) < 5600:
            # 横担的方向：Blender 里和 +x 夹角 yaw → 游戏里原型的横担沿 X，绕 Y 转 yaw
            recs.append((int(np.floor(Z / TCELL)), int(np.floor(X / TCELL)), X, Z, pi_, 1.0, p['h'] / PH, p['yaw'] % (2 * np.pi)))
    recs.sort(key=lambda r: (r[0], r[1]))
    NC = int(5632 / TCELL)      # ±88 格
    rows = [''] * (2 * NC); ids = [0] * (2 * NC + 1); nrec = 0
    cur = {}
    for r in recs: cur.setdefault(r[0], {}).setdefault(r[1], []).append(r)
    for cz in range(-NC, NC):
        ids[cz + NC] = nrec
        out = []
        for cx in sorted(cur.get(cz, {})):
            lst = cur[cz][cx]
            out.append(enc2([cx + NC]) + enc2([len(lst)]))
            for (_, _, X, Z, si, fx, fy, yaw) in lst:
                ix = min(255, int((X - cx * TCELL) * 4)); iz = min(255, int((Z - cz * TCELL) * 4))
                out.append(enc3([ix + 256 * iz]) + enc1([si, int(np.clip(round((fx - 0.3) / 0.02), 0, 91)), int(np.clip(round((fy - 0.3) / 0.02), 0, 91)), int(round(yaw / (2 * np.pi) * 92)) % 92]))
            nrec += len(lst)
        rows[cz + NC] = ''.join(out)
    ids[2 * NC] = nrec
    # ---- 岩石
    rrecs = []; far_rocks = []
    for i in range(8):
        a = scat('Dolomite %02d' % i)
        X = a[:, 0] * S; Z = -a[:, 1] * S; Yc = a[:, 2] * S
        Yg = G.terrain(X, Z)
        for j in range(len(a)):
            Rg = A_BG @ rot_b(a[j, 6], a[j, 7], a[j, 8]) @ A_BG.T
            rx, ry, rz = orient(Rg)
            # 原型在游戏坐标里的三个轴 = Blender 的 (x, z, −y)：大小跟着换
            sx, sy, sz = a[j, 3], a[j, 5], a[j, 4]
            rrecs.append((int(np.floor(Z[j] / TCELL)), int(np.floor(X[j] / TCELL)), X[j], Z[j], i, Yc[j] - Yg[j], sx, sy, sz, rx, ry, rz))
            if max(a[j, 3], a[j, 4]) >= 2.5: far_rocks.append((X[j], Yc[j], Z[j], Rg, np.array([a[j, 3], a[j, 4], a[j, 5]]) * S, i))
    rrecs.sort(key=lambda r: (r[0], r[1]))
    def qlog(v): return int(np.clip(round(np.log(max(v, 0.25) / 0.25) / np.log(1.047)), 0, 91))
    def qang(v, lim): return int(np.clip(round((v + lim) / (2 * lim) * 91), 0, 91))
    rrows = [''] * (2 * NC); rids = [0] * (2 * NC + 1); nr = 0
    cur = {}
    for r in rrecs: cur.setdefault(r[0], {}).setdefault(r[1], []).append(r)
    for cz in range(-NC, NC):
        rids[cz + NC] = nr
        out = []
        for cx in sorted(cur.get(cz, {})):
            lst = cur[cz][cx]
            out.append(enc2([cx + NC]) + enc2([len(lst)]))
            for (_, _, X, Z, i, dy, sx, sy, sz, rx, ry, rz) in lst:
                ix = min(255, int((X - cx * TCELL) * 4)); iz = min(255, int((Z - cz * TCELL) * 4))
                out.append(enc3([ix + 256 * iz]) + enc1([i, int(np.clip(round((dy + 9.2) / 0.2), 0, 91)), qlog(sx), qlog(sy), qlog(sz), qang(rx, np.pi / 2), qang(ry, np.pi), qang(rz, np.pi)]))
            nr += len(lst)
        rrows[cz + NC] = ''.join(out)
    rids[2 * NC] = nr
    n_out = sum(1 for t in far_trees if not (abs(t[0]) < 5600 and abs(t[2]) < 5600))
    print('   散布表：树 / 灌木 / 电线杆 %d 棵（谷外山坡上另有 %d 棵只进远景块）、岩石 %d 块（2.5 米以上进远景块的 %d 块）' % (nrec, n_out, nr, len(far_rocks)))

    # ---- 远景林块（200 米一块）：每棵树照散布表里自己的位置、朝向、大小摆一个低模，一块并成一个网格。
    #   谷里每块两档：细的（v…：一棵二三十片的树冠外壳 + 树干，980～3000 格用）、粗的（w…：一棵五到十五片，更远用；灌木不进）；
    #   谷外山坡上的（o…，400 米一块）只有粗的。2.5 米以上的岩石一块 8 个三角形
    gf = Glb(); gfm = gf.material('VermilionPalette', png=png)
    OP, ON = octa()
    tiles = {}
    def tkey(X, Z):
        # 谷里 200 米一块（近了换成一棵棵画的那一套，块要小）；谷外山坡上的 400 米一块（只有远景，块大一点、块数少）
        if abs(X) < 5600 and abs(Z) < 5600: return (0, int(np.floor(X / FTILE)) + 10, int(np.floor(Z / FTILE)) + 10)
        return (1, int(np.floor(X / (2 * FTILE))) + 8, int(np.floor(Z / (2 * FTILE))) + 8)
    for rec in far_trees:
        tiles.setdefault(tkey(rec[0], rec[2]), {'t': [], 'r': []})['t'].append(rec)
    for rk in far_rocks:
        tiles.setdefault(tkey(rk[0], rk[2]), {'t': [], 'r': []})['r'].append(rk)
    tmeta = []
    rock_mats = [lib['Dolomite %02d' % i]['mats'][0] for i in range(8)]
    def tree_mesh(trees, level, bushes):
        """一块里的树并成一个带索引的网格：level 0 细、1 粗。返回 [(V, N, UV, I)…]（一种树一段）"""
        out = []
        by = {}
        for rec in trees:
            if rec[6] == 'bush' and not bushes: continue
            by.setdefault(rec[7], []).append(rec)
        for si in sorted(by):
            bmod = block_models[si][level]
            Vm, Nm, Fm = bmod['V'], bmod['N'], bmod['F']
            L = np.array([(r[0], r[1], r[2], r[3], r[4], r[5]) for r in by[si]])
            n, nv = len(L), len(Vm)
            ca, sa = np.cos(L[:, 5])[:, None], np.sin(L[:, 5])[:, None]
            sx, sy = L[:, 3][:, None], L[:, 4][:, None]
            x, y, z = Vm[None, :, 0] * sx, Vm[None, :, 1] * sy, Vm[None, :, 2] * sx
            Pg = np.stack([x * ca + z * sa + L[:, 0][:, None], y + L[:, 1][:, None], -x * sa + z * ca + L[:, 2][:, None]], axis=-1)
            nx, ny, nz = Nm[None, :, 0] / sx, Nm[None, :, 1] / sy, Nm[None, :, 2] / sx
            Ng = np.stack([nx * ca + nz * sa, ny, -nx * sa + nz * ca], axis=-1); Ng /= np.maximum(np.linalg.norm(Ng, axis=-1, keepdims=True), 1e-12)
            # 每棵树一个叶色：照这一种各叶色的面积比例挑（按位置算的随机数，每次出来一样）；深浅三档也照位置
            h1 = np.abs(np.sin(L[:, 0] * 12.9898 + L[:, 2] * 78.233) * 43758.5453) % 1.0
            h2 = (np.abs(L[:, 0] * 7.3 + L[:, 2] * 3.1).astype(np.int64) % 3)
            lp = bmod['leaf_p'][np.minimum(np.searchsorted(np.cumsum(bmod['leaf_w']), h1), len(bmod['leaf_p']) - 1)]
            uvl = uvt[lp, h2]                                   # (棵, 2)
            uvw = uvt[bmod['wood_p'], h2]
            UV = np.where(bmod['wood'][None, :, None], uvw[:, None, :], uvl[:, None, :])
            I = Fm[None, :, :] + (np.arange(n) * nv)[:, None, None]
            out.append((Pg.reshape(-1, 3), Ng.reshape(-1, 3), UV.reshape(-1, 2), I.reshape(-1, 3)))
        return out
    OV = np.array([(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)], dtype=np.float64) * 0.5      # 八面体的六个顶点（Blender 轴）
    OF = np.array([(0, 2, 4), (2, 1, 4), (1, 3, 4), (3, 0, 4), (2, 0, 5), (1, 2, 5), (3, 1, 5), (0, 3, 5)])
    def rock_mesh(rocks, min_size=0.0):
        """大石头：一块一个八面体，共用顶点（六个顶点、法线朝外）。min_size：比这小的不要（格）"""
        Vs, Ns, Us, Is = [], [], [], []; nv = 0
        for (X, Y, Z, Rg, sz, i) in rocks:
            if max(sz[0], sz[1]) < min_size: continue
            Pl = OV * np.array([sz[0], sz[1], sz[2]])            # Blender 轴上的大小
            Pl = np.stack([Pl[:, 0], Pl[:, 2], -Pl[:, 1]], axis=-1)      # → 游戏轴
            Nl = OV / np.array([sz[0], sz[1], sz[2]]); Nl = np.stack([Nl[:, 0], Nl[:, 2], -Nl[:, 1]], axis=-1); Nl = Nl / np.linalg.norm(Nl, axis=-1, keepdims=True)
            hsh = int(abs(X * 5.7 + Z * 2.3))
            uv = uvt[pal.names.index(rock_mats[i]), hsh % 3]
            Vs.append(Pl @ Rg.T + np.array([X, Y, Z])); Ns.append(Nl @ Rg.T); Us.append(np.broadcast_to(uv, (6, 2))); Is.append(OF + nv); nv += 6
        if not Vs: return []
        return [(np.concatenate(Vs), np.concatenate(Ns), np.concatenate(Us), np.concatenate(Is))]
    ntri = {0: 0, 1: 0, 2: 0}
    for (ring, tx, tz) in sorted(tiles):
        T_ = tiles[(ring, tx, tz)]
        for (lvl, letter) in (((0, 'v'), (1, 'w')) if ring == 0 else ((1, 'o'),)):
            segs = tree_mesh(T_['t'], lvl, lvl == 0) + rock_mesh(T_['r'], 0.0 if letter == 'v' else 11.0)     # 粗的那档、谷外：4 米以上的石头才要
            if not segs: continue
            # 一个网格最多 18000 个三角形、65000 个顶点：超了分成几个零件
            groups = [[]]; gt = gv = 0
            for sg in segs:
                V, NN, U, I = sg
                # 一种树太多：这一段自己再切（整棵整棵地切不了那么细，照三角形切，顶点重新编号）
                for k0 in range(0, len(I), 18000):
                    Ik = I[k0:k0 + 18000]; used = np.unique(Ik); remap = np.zeros(len(V), dtype=np.int64); remap[used] = np.arange(len(used))
                    piece = (V[used], NN[used], U[used], remap[Ik])
                    if gt + len(Ik) > 18000 or gv + len(used) > 60000:
                        groups.append([]); gt = gv = 0
                    groups[-1].append(piece); gt += len(Ik); gv += len(used)
            groups = [gr for gr in groups if gr]
            for k, gr in enumerate(groups):
                off = np.cumsum([0] + [len(pc[0]) for pc in gr])
                V = np.concatenate([pc[0] for pc in gr]); NN = np.concatenate([pc[1] for pc in gr]); U = np.concatenate([pc[2] for pc in gr])
                I = np.concatenate([pc[3] + off[q] for q, pc in enumerate(gr)])
                nm = '%s%02d_%02d%s' % (letter, tx, tz, '' if len(groups) == 1 else '_%d' % k)
                c, s = gf.add('P_vpf__' + nm, V.astype(np.float32), NN.astype(np.float32), U.astype(np.float32), I, gfm)
                rg = 2 if letter == 'w' else ring
                tmeta.append((nm, rg, tx, tz, c, s, len(T_['t']), len(T_['r'])))
                ntri[rg] += len(I)
    print('   远景林块：谷里细的 %d 个三角形、粗的 %d，谷外 %d' % (ntri[0], ntri[2], ntri[1]))
    n, t = gf.save(os.path.join(MODELS, 'vermilion_forest.glb'))
    print('   vermilion_forest.glb：%d 块、%d 个三角形、%.1f MB' % (n, t, os.path.getsize(os.path.join(MODELS, 'vermilion_forest.glb')) / 1e6))

    # ---- Lua
    def f(v, nd=2): return lua_num(float(v), nd)
    with open(os.path.join(RS, 'VermilionFlora.lua'), 'w', encoding='utf-8', newline='\n') as fo:
        fo.write(HEAD + '的树、灌木、电线杆、岩石（照 Blender 里的散布表，一棵不差）。\n'
                 '--   species[i]（序号从 0 起）= { key 模型键, fam 族（conifer 针叶 / broad 阔叶 / poplar 杨树 / bush 灌木 / pole 电线杆）, h 标准大小时的高（格）, w 冠幅（格）, col 叶色,\n'
                 '--     near / mid / far = { c 包围盒中心（相对树根）, s 大小, tris }：近处、中等、轮廓三档原型（models/vermilion/vermilion_flora.glb 里的 N_<键>__Body、N_<键>_m__Body、N_<键>_p__Body）}\n'
                 '--   trees：每 64 格一格，一行（Z 方向第几格，从北往南，共 %d 行）一个字符串；行里一格一段：格的 X 序号（两个字符，从 0 起 = 第 −%d 格）、几棵（两个字符）、\n'
                 '--     再每棵 7 个字符：位置（三个字符：格里的 x × 4 + 256 × z × 4）、种（一个字符）、宽的倍数（(q × 0.02 + 0.3)）、高的倍数、朝向（q × 2π / 92）\n'
                 '--   treeIds[行] = 这一行第一棵的编号（从 0 起；最后多一项 = 总数）。rocks / rockIds 同样的排法，每块 11 个字符：位置、种（0～7）、\n'
                 '--     中心比地面高多少（q × 0.2 − 9.2 格）、三个方向的大小（0.25 × 1.047^q 米）、rx / ry / rz（CFrame.fromOrientation；rx 满幅 ±90°、ry rz ±180°，91 档）\n'
                 '--   tiles：远景林块（models/vermilion/vermilion_forest.glb 的 P_vpf__<名字>）= { 名字, 哪一圈（0 谷里 200 米一块的细档：列 = floor(x / 560) + 10；2 同一块的粗档（更远用）；1 谷外 400 米一块：列 = floor(x / 1120) + 8）, 列, 行, 中心 x, y, z, 大小 x, y, z }\n' % (2 * NC, NC))
        fo.write('return {\nCELL = %d, NC = %d, SINK = %s, TILE = %s,\nspecies = {\n' % (TCELL, NC, f(SINK, 3), f(FTILE)))
        for i, sp in enumerate(spec):
            def pr(k):
                p = protos[k]
                return '{c={%s},s={%s},tris=%d}' % (','.join(f(v, 3) for v in p['c']), ','.join(f(v, 3) for v in p['s']), p['tris'])
            k = sp['key']
            lc = [int(round(float(v) * 255)) for v in mats[sp['leaf']]['col']]      # 叶色（贴图没出来 / 没导入模型时用）
            fo.write('[%d]={key="%s",fam="%s",h=%s,w=%s,n=%d,col={%d,%d,%d},near=%s,mid=%s,far=%s},\n' % (i, k, sp['fam'], f(sp['h']), f(sp['w']), sp['n'], lc[0], lc[1], lc[2], pr(k), pr(k + '_m') if k + '_m' in protos else pr(k), pr(k + '_p') if k + '_p' in protos else pr(k)))
        fo.write('},\nrockProto = {\n')
        for i in range(8):
            p = protos['vprk%d' % i]
            rc = [int(round(float(v) * 255)) for v in mats[rock_mats[i]]['col']]
            fo.write('[%d]={key="vprk%d",c={%s},s={%s},tris=%d,col={%d,%d,%d}},\n' % (i, i, ','.join(f(v, 3) for v in p['c']), ','.join(f(v, 3) for v in p['s']), p['tris'], rc[0], rc[1], rc[2]))
        fo.write('},\ntreeIds = {' + ','.join(str(v) for v in ids) + '},\nrockIds = {' + ','.join(str(v) for v in rids) + '},\ntrees = {\n')
        for r in rows: fo.write('"' + r + '",\n')
        fo.write('},\nrocks = {\n')
        for r in rrows: fo.write('"' + r + '",\n')
        fo.write('},\ntiles = {\n')
        for (nm, ring, tx, tz, c, s, nt, nrk) in tmeta:
            fo.write('{"%s",%d,%d,%d,%s,%s},\n' % (nm, ring, tx, tz, ','.join(f(v, 1) for v in c), ','.join(f(v, 1) for v in s)))
        fo.write('},\n}\n')
    print('   VermilionFlora.lua %.2f MB；远景块 %d 块' % (os.path.getsize(os.path.join(RS, 'VermilionFlora.lua')) / 1e6, len(tmeta)))

if 'flora' in STEPS: print('植被'); step_flora()

# ---------------------------------------------------------------- 谷外的雪山（光滑网格）
#   照游戏里的地形函数切（看见的山就是飞机撞得到的山）：贴着谷的一圈 16 米一格（±6092.8～±8960 格，1792 格一块），
#   再往外 128 格一格（到 ±18432 格 ≈ 6.6 公里，2048 格一块）；更远的由 Client/HoggarFar.lua 照同一个函数用楔形零件拼（在雾里）。
#   颜色：照 Blender 里那个材质的算法（矮处林子的深绿 → 灰岩 → 按高度和坡度挂雪）一片三角形一个色，走同一张调色板
MT_COLS = {
    'mt_wood0': (38, 53, 41), 'mt_wood1': (58, 68, 46), 'mt_wood2': (78, 83, 51), 'mt_wood3': (98, 98, 57),
    'mt_rock0': (53, 56, 58), 'mt_rock1': (76, 77, 75), 'mt_rock2': (100, 98, 92), 'mt_rock3': (123, 118, 108), 'mt_rock4': (146, 139, 125),
    'mt_mix0': (70, 72, 58), 'mt_mix1': (92, 92, 72), 'mt_mix2': (112, 110, 88),
    'mt_snow0': (222, 231, 237), 'mt_snow1': (204, 216, 226), 'mt_snow2': (178, 188, 196), 'mt_snow3': (150, 156, 158),
}

def vnoise2(x, z):
    """和 VermilionTerrain.lua 的 vnoise 一样的值噪声（整数格点的伪随机，只用乘、取余）"""
    def h(i, k):
        v = (i * 7919 + k * 104729 + 1013904223) % 2147483647
        v = (v * 48271) % 2147483647
        v = (v * 48271) % 2147483647
        return v / 2147483647
    i = np.floor(x).astype(np.int64); k = np.floor(z).astype(np.int64)
    fx = x - i; fz = z - k
    u = fx * fx * (3 - 2 * fx); v = fz * fz * (3 - 2 * fz)
    a, b, c, d = h(i, k), h(i + 1, k), h(i, k + 1), h(i + 1, k + 1)
    return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v

def mountain_rgb(x, z, hgt, slope):
    """这一点山的颜色（0～255）：x、z、高（格），坡度（升 / 走）"""
    def ramp(v, a, b): return np.clip((v - a) / (b - a), 0, 1)
    nzv = 1 / np.sqrt(1 + slope * slope)
    n1 = vnoise2(x / 1200, z / 1200) * 0.6 + vnoise2(x / 420 + 31.7, z / 420 - 8.3) * 0.4
    n2 = vnoise2(x / 64 + 5.1, z / 64 + 9.7)
    hm = hgt / S
    snow = ramp((hm + 1040 * n1 + 1210 * nzv + 468 * n2) / 4620, 0.545, 0.589)
    # 岩石的深浅：Blender 里跟着 22 米一个周期的噪声走——山的网格一片三角形就四五十米，照搬会一片深一片浅地花；
    #   这里换成大尺度的起伏 + 坡度（陡壁深、缓坡浅），片与片之间是连着变的
    n3 = vnoise2(x / 700 + 11.3, z / 700 - 4.9) * 0.65 + vnoise2(x / 260 - 7.1, z / 260 + 2.3) * 0.35
    tone = np.clip(0.62 + (n3 - 0.5) * 0.7 - np.clip(slope - 0.5, 0, 1.6) * 0.22, 0, 1)
    rock = np.array([53, 56, 58.0]) + (np.array([146, 139, 125.0]) - np.array([53, 56, 58.0])) * tone[..., None]
    wood = np.array([38, 53, 41.0]) + (np.array([98, 98, 57.0]) - np.array([38, 53, 41.0])) * ramp(n1, 0.32, 0.68)[..., None]
    base = wood + (rock - wood) * ramp(hm / 1400, 0.19, 0.41)[..., None]
    snowc = np.array([222, 231, 237.0]) - np.array([70, 74, 78.0]) * np.clip((slope - 0.6) / 1.2, 0, 1)[..., None]       # 陡的雪面暗一点（露岩）
    return base + (snowc - base) * snow[..., None]

def step_far():
    """谷外的雪山（12-19 重做，用户「还是不如 codex 做的那个 blender」）：原来一片三角形一个调色板里的颜色，看着棱角分明、雪和岩石一大块一大块。
    现在：共用顶点、法线取地形的坡（平滑着色）；颜色和凹凸是 Blender 里那个材质（Dolomite • wind-scoured snow：雪线 = 高度 + 噪声 + 坡向）
    原样烘出来的贴图（tools/vermilion/bake.py far：底色 + 法线贴图，拼在几张 1024² 的贴图集里，a 圈一块 256²、b 圈一块 128²）。
    先跑一遍这里出网格和 UV（贴图用灰的占位），bake.py far 照这个 GLB 烘，再跑一遍这里把烘好的图装进去。"""
    from PIL import Image
    import io
    G = TN.Game(load_grids())
    g = Glb()
    bdir = os.path.join(CACHE, 'bake_far')
    # ---- 先把块列出来、排贴图集
    specs = []
    def want(name, x0, z0, step, n, lo_in, hi_out, sink_in, ring):
        cxs = x0 + step * (np.arange(n) + 0.5); czs = z0 + step * (np.arange(n) + 0.5)
        CX, CZ = np.meshgrid(cxs, czs)
        m = np.maximum(np.abs(CX), np.abs(CZ))
        keep = (m > lo_in) & (m < hi_out)
        if keep.any(): specs.append(dict(name=name, x0=x0, z0=z0, step=step, n=n, keep=keep, sink_in=sink_in, ring=ring))
    st1, n1 = 44.8, 40       # 第一圈：16 米一格
    for tz in range(10):
        for tx in range(10):
            want('a%d%d' % (tx, tz), -8960 + tx * st1 * n1, -8960 + tz * st1 * n1, st1, n1, 6092.8, 8960.0, 6144.0, 'a')
    st2, n2 = 128.0, 16      # 第二圈：128 格一格
    for tz in range(18):
        for tx in range(18):
            want('b%02d_%02d' % (tx, tz), -18432 + tx * st2 * n2, -18432 + tz * st2 * n2, st2, n2, 8960.0, 18432.0, None, 'b')
    APX, GUT = 1024, 4
    atlases = []            # { name, K 一边几格, objs }
    cnt = {'a': 0, 'b': 0}
    for sp in specs:
        K = 4 if sp['ring'] == 'a' else 8
        k = cnt[sp['ring']]; cnt[sp['ring']] += 1
        ai, cell = k // (K * K), k % (K * K)
        nm = '%s%d' % (sp['ring'], ai)
        if not atlases or atlases[-1]['name'] != nm:
            if not any(a['name'] == nm for a in atlases): atlases.append(dict(name=nm, K=K, objs=[]))
        sp['atlas'] = next(a for a in atlases if a['name'] == nm); sp['cell'] = (cell % K, cell // K)
    baked = all(os.path.exists(os.path.join(bdir, '%s_%s.png' % (k, a['name']))) for a in atlases for k in ('c', 'n'))
    b = io.BytesIO(); Image.new('RGB', (8, 8), (0, 232, 0)).save(b, 'PNG')       # 粗糙度 0.91、不是金属（G 粗糙度、B 金属度）
    mr = g.texture('vpm_rough', b.getvalue(), 'image/png', True)
    for a in atlases:
        if baked:
            cb = io.BytesIO(); Image.open(os.path.join(bdir, 'c_%s.png' % a['name'])).convert('RGB').save(cb, 'JPEG', quality=90, subsampling=0)
            nb = open(os.path.join(bdir, 'n_%s.png' % a['name']), 'rb').read()
            a['mat'] = g.material('vpm_' + a['name'], jpg=cb.getvalue(), nearest=False, normal_png=nb, mr_tex=mr)
        else:
            pb = io.BytesIO(); Image.new('RGB', (16, 16), (128, 126, 120)).save(pb, 'PNG')
            a['mat'] = g.material('vpm_' + a['name'], png=pb.getvalue(), nearest=False, mr_tex=mr)
    print('   贴图集 %d 张（a 圈 %d 块、b 圈 %d 块）：%s' % (len(atlases), cnt['a'], cnt['b'], 'Blender 烘好的' if baked else '还没烘（灰的占位；跑 bake.py far 以后再跑一遍）'))
    meta = []
    for sp in specs:
        x0, z0, step, n, keep, sink_in = sp['x0'], sp['z0'], sp['step'], sp['n'], sp['keep'], sp['sink_in']
        xs = x0 + step * np.arange(n + 1); zs = z0 + step * np.arange(n + 1)
        XX, ZZ = np.meshgrid(xs, zs)
        H = G.terrain(XX, ZZ)
        e = step * 0.5
        gx = (G.terrain(XX + e, ZZ) - G.terrain(XX - e, ZZ)) / (2 * e); gz = (G.terrain(XX, ZZ + e) - G.terrain(XX, ZZ - e)) / (2 * e)
        Nv = np.stack([-gx, np.ones_like(gx), -gz], axis=-1); Nv /= np.linalg.norm(Nv, axis=-1, keepdims=True)
        if sink_in is not None:        # 压在体素那一块里的顶点沉下去（体素盖着）
            ins = (np.abs(XX) < sink_in) & (np.abs(ZZ) < sink_in)
            H = np.where(ins, H - 10.0, H)
        size = n + 1
        Pv = np.stack([XX, H, ZZ], axis=-1).reshape(-1, 3); Nv = Nv.reshape(-1, 3)
        K = sp['atlas']['K']; cs = APX / K; ci, cj = sp['cell']
        JJ, II = np.meshgrid(np.arange(size) / n, np.arange(size) / n, indexing='ij')      # JJ 沿 z（行）、II 沿 x（列）
        UVv = np.stack([(ci * cs + GUT + II * (cs - 2 * GUT)) / APX, (cj * cs + GUT + JJ * (cs - 2 * GUT)) / APX], axis=-1).reshape(-1, 2)
        iz, ix = np.nonzero(keep)
        i00 = iz * size + ix; i10 = i00 + 1; i01 = i00 + size; i11 = i01 + 1
        # 每格两片三角形（按对角线两头的高差挑短的那条对角线）
        d1 = np.abs(Pv[i00, 1] - Pv[i11, 1]); d2 = np.abs(Pv[i10, 1] - Pv[i01, 1])
        a_ = d1 <= d2
        T1 = np.where(a_[:, None], np.stack([i00, i01, i11], 1), np.stack([i00, i01, i10], 1))
        T2 = np.where(a_[:, None], np.stack([i00, i11, i10], 1), np.stack([i10, i01, i11], 1))
        I = np.concatenate([T1, T2])
        # 裙边：这一块留下来的格子的外沿往下 skirt 格（两档接缝、和体素的接缝不露缝）；顶点另起一份（同样的 UV、法线）
        skirt = 90.0 if step < 100 else 260.0
        kp = np.zeros((n + 2, n + 2), dtype=bool); kp[1:-1, 1:-1] = keep
        ed = []
        for j, i in zip(iz, ix):
            if not kp[j, i + 1]: ed.append((j * size + i + 1, j * size + i))                          # 北边
            if not kp[j + 2, i + 1]: ed.append(((j + 1) * size + i, (j + 1) * size + i + 1))            # 南边
            if not kp[j + 1, i]: ed.append((j * size + i, (j + 1) * size + i))                          # 西边
            if not kp[j + 1, i + 2]: ed.append(((j + 1) * size + i + 1, j * size + i + 1))              # 东边
        V, NN, U = Pv, Nv, UVv
        if ed:
            ed = np.array(ed); ids = np.unique(ed.reshape(-1))
            low = np.full(len(Pv), -1, dtype=np.int64); low[ids] = len(Pv) + np.arange(len(ids))
            Vl = Pv[ids].copy(); Vl[:, 1] -= skirt
            V = np.concatenate([Pv, Vl]); NN = np.concatenate([Nv, Nv[ids]]); U = np.concatenate([UVv, UVv[ids]])
            pa, pb_ = ed[:, 0], ed[:, 1]
            I = np.concatenate([I, np.stack([pa, low[pa], pb_], 1), np.stack([pb_, low[pa], low[pb_]], 1)])
        # Roblox 的零件每个方向最大 2048 格：这一块上下跨得比它高的按高度切成几层，一层一块网格（三角形按中心的高分到层里）
        ty = V[I, 1]
        lo_y, hi_y = float(ty.min()), float(ty.max())
        nb = 1 if hi_y - lo_y <= 2000 else int(np.ceil((hi_y - lo_y) / 1600.0))
        band = np.minimum(((ty.mean(1) - lo_y) / ((hi_y - lo_y) / nb + 1e-9)).astype(int), nb - 1)
        for bi in range(nb):
            Ib = I[band == bi]
            if not len(Ib): continue
            used = np.unique(Ib.reshape(-1)); remap = np.full(len(V), -1, dtype=np.int64); remap[used] = np.arange(len(used))
            nm = sp['name'] if nb == 1 else '%s_%d' % (sp['name'], bi)
            cc, ss = g.add('P_vpm__' + nm, V[used].astype(np.float32), NN[used].astype(np.float32), U[used].astype(np.float32), remap[Ib], sp['atlas']['mat'])
            assert max(ss) <= 2048.0 + 1e-6, (nm, ss)
            meta.append((nm, cc, ss, len(Ib)))
            sp['atlas']['objs'].append('P_vpm__' + nm)
    n, t = g.save(os.path.join(MODELS, 'vermilion_far.glb'))
    print('   vermilion_far.glb：%d 块、%d 个三角形、%.1f MB' % (n, t, os.path.getsize(os.path.join(MODELS, 'vermilion_far.glb')) / 1e6))
    json.dump({'atlases': [dict(name=a['name'], objs=a['objs']) for a in atlases], 'size': APX}, open(os.path.join(CACHE, 'far_bake.json'), 'w'), indent=1)
    def f(v, nd=1): return lua_num(float(v), nd)
    with open(os.path.join(RS, 'VermilionFar.lua'), 'w', encoding='utf-8', newline='\n') as fo:
        fo.write(HEAD + '谷外的雪山网格（models/vermilion/vermilion_far.glb，零件叫 P_vpm__<名字>）：{ 名字, 中心 x, y, z, 大小 x, y, z }。\n'
                 '--   照地形函数切的光滑网格：a 开头的一圈 16 米一格（到 ±8960 格），b 开头的 128 格一格（到 ±OUT 格）；客户端（VermilionView.lua）照这里的数摆\n'
                 'return { OUT = 18432, tiles = {\n')
        for (name, c, s2, nt) in meta:
            fo.write('{"%s",%s,%s},\n' % (name, ','.join(f(v) for v in c), ','.join(f(v) for v in s2)))
        fo.write('} }\n')
    print('   VermilionFar.lua：%d 块' % len(meta))

# ---------------------------------------------------------------- 小地图：Blender 里那张地表图
# ---------------------------------------------------------------- 地表皮：原地面一比一（12-19 用户「为什么不能把原地面一比一放进来」）
#   Roblox 的体素地形贴不了自己的图（一种材质一个颜色），原来只能拿十种材质去仿 Blender 那张地表图。这里把谷地的地面另做成带那张图的网格：
#   · 形状：照游戏的地形函数切（车、树、房子都是照这个函数摆的，贴得严丝合缝）。按 200 米一块（560 格，同远景林块的 20 × 20 块）；
#     每块按地形的起伏挑一档格距——22.4 / 11.2 / 5.6 格，挑误差不超过 SKIN_TOL 格的最粗一档（草场平，粗的就够；河岸、田埂要细的）；
#     5.6 格那一档一块切成四片（一片不超过 50 × 50 格 = 5000 个三角形）。每片四周带一圈往下的裙边（相邻两片格距不一样也不露缝）
#   · 贴图：那张 4096² 的图切成 4 × 4 张 1024²（同小地图那 16 张），一张管 5 × 5 块；UV 往里收半个像素（不串到隔壁那张）
#   · 和体素地形的上下关系（游戏里体素沉在皮下面 Map.SKIN.sink 格，只管物理）：水边（地面离水面不到 1.2 格）皮往下收、让体素露出来
#     （水线那一条是体素的泥 / 沙）；谷边 120 格以内皮也往下收（外面是体素的岩壁、导入的雪山）。整格都在水下 0.8 格以下的不要
SKIN_TOL, SKIN_SKIRT, SKIN_N = 0.45, 3.0, 128
#   三角形怎么切：一块 128 × 128 格（4.375 格一格），按「直角三角形逐级对半分」的办法自适应地切（RTIN，同 Mapbox 的 martini）——
#   一个三角形斜边中点的地形和两头连线差得多（连同它下面所有更小的三角形的差）超过 SKIN_TOL 格就对半分，否则就用这一个大三角形。
#   草场上一个三角形几十米，河岸、田埂、岩坡上细到四五格；一块里没有 T 形接头（不裂缝），块和块之间靠裙边
def _rtin_coords(n):
    """n = 2^k：每个三角形（按 martini 的编号）的斜边两端 (ax, ay, bx, by)"""
    nt = n * n * 2 - 2
    co = np.zeros((nt, 4), dtype=np.int32)
    for i in range(nt):
        tid = i + 2
        ax = ay = bx = by = cx = cy = 0
        if tid & 1: bx = by = cx = n
        else: ax = ay = cy = n
        tid >>= 1
        while tid > 1:
            mx, my = (ax + bx) >> 1, (ay + by) >> 1
            if tid & 1: bx, by = ax, ay; ax, ay = cx, cy
            else: ax, ay = bx, by; bx, by = cx, cy
            cx, cy = mx, my
            tid >>= 1
        co[i] = (ax, ay, bx, by)
    return co
_RTIN = {}
def rtin_errors(F, W=None):
    """F：(n+1) × (n+1) 的高度（[行 y, 列 x]）。返回每个节点的误差表（那个节点当斜边中点时，不分下去最多差多少）。
    W：同样大小的权重（0 = 这个节点差多少都不算：岩壁里不铺皮，不用为它细分）"""
    n = F.shape[0] - 1; size = n + 1
    if n not in _RTIN: _RTIN[n] = _rtin_coords(n)
    co = _RTIN[n]
    nt = len(co); npar = nt - n * n
    E = np.zeros(size * size, dtype=np.float64)
    T = F.reshape(-1).tolist(); El = E.tolist()
    Wl = W.reshape(-1).tolist() if W is not None else None
    col = co.tolist()
    for i in range(nt - 1, -1, -1):
        ax, ay, bx, by = col[i]
        mx, my = (ax + bx) >> 1, (ay + by) >> 1
        cx, cy = mx + my - ay, my + ax - mx
        mi = my * size + mx
        err = abs((T[ay * size + ax] + T[by * size + bx]) * 0.5 - T[mi])
        if Wl is not None: err *= Wl[mi]
        if err > El[mi]: El[mi] = err
        if i < npar:
            l = El[((ay + cy) >> 1) * size + ((ax + cx) >> 1)]; r = El[((by + cy) >> 1) * size + ((bx + cx) >> 1)]
            if l > El[mi]: El[mi] = l
            if r > El[mi]: El[mi] = r
    return El
def rtin_mesh(El, n, tol):
    """照误差表切：返回三角形的节点号 [(a, b, c), …]（节点号 = 行 × (n+1) + 列）"""
    size = n + 1; out = []
    stack = [(0, 0, n, n, n, 0), (n, n, 0, 0, 0, n)]
    while stack:
        ax, ay, bx, by, cx, cy = stack.pop()
        mx, my = (ax + bx) >> 1, (ay + by) >> 1
        if abs(ax - cx) + abs(ay - cy) > 1 and El[my * size + mx] > tol:
            stack.append((cx, cy, ax, ay, mx, my)); stack.append((bx, by, cx, cy, mx, my))
        else:
            out.append((ay * size + ax, by * size + bx, cy * size + cx))
    return out
def _rle_bits(B):
    """0 / 1 交替的游程（先是 0 的），一段一个字符（0～90），更长的：91 + 三个字符"""
    B = np.asarray(B, dtype=np.int8).reshape(-1)
    edges = np.flatnonzero(np.diff(B)) + 1
    runs = np.diff(np.concatenate([[0], edges, [len(B)]])).tolist()
    if B[0] == 1: runs = [0] + runs
    out = []
    for L in runs:
        out.append(enc1([L]) if L < 91 else enc1([91]) + enc3([L]))
    return ''.join(out)
def skin_y(h, x, z, rock_d):
    """皮的高度：地形函数 h（格）在水边、谷边、岩石边上往下收多少。rock_d：这一点离岩石 / 板岩几格材质格（0 = 就在岩石上，1 = 挨着，2 = 更远）"""
    d = 0.6 * np.clip((1.2 - h) / 1.2, 0, 1)
    e = np.minimum(TN.VH - np.abs(x), TN.VH - np.abs(z))
    d = d + 1.0 * np.clip(1 - e / 120.0, 0, 1)
    d = d + np.where(rock_d <= 0, 1.0, np.where(rock_d == 1, 0.5, 0.0))
    return h - d
def step_ground():
    from PIL import Image
    import io
    Image.MAX_IMAGE_PIXELS = None
    G = TN.Game(load_grids())
    g = Glb()
    mats = {}
    # 贴图：有 Blender 烘出来的整套（tools/vermilion/bake.py ground：原图 × 两层噪声，10 × 10 张 1024²，一张盖 1120 格 = 2 × 2 块）就用它；
    #   没有就把那张 4096² 的原图切成 4 × 4 张（一张盖 2800 格 = 5 × 5 块）
    bdir = os.path.join(CACHE, 'bake_ground')
    baked = all(os.path.exists(os.path.join(bdir, 'g%d_%d.png' % (c, r))) for r in range(10) for c in range(10))
    TG, TSPAN = (10, 1120.0) if baked else (4, 2800.0)
    if baked:
        for r in range(10):
            for c in range(10):
                t = Image.open(os.path.join(bdir, 'g%d_%d.png' % (c, r))).convert('RGB')
                assert t.size == (1024, 1024), t.size
                b = io.BytesIO(); t.save(b, 'JPEG', quality=88, subsampling=1)
                mats[(r, c)] = g.material('vpgnd%d%d' % (r, c), jpg=b.getvalue(), nearest=False, rough=1.0)
    else:
        img = Image.open(os.path.join(CACHE, 'img_ground.png')).convert('RGB')
        assert img.size == (4096, 4096), img.size
        for r in range(4):
            for c in range(4):
                t = img.crop((c * 1024, r * 1024, (c + 1) * 1024, (r + 1) * 1024))
                b = io.BytesIO(); t.save(b, 'JPEG', quality=92, subsampling=0)
                mats[(r, c)] = g.material('vpgnd%d%d' % (r, c), jpg=b.getvalue(), nearest=False, rough=1.0)
    print('   贴图：%s' % ('Blender 烘的 100 张（原图 × 两层噪声，一个像素 %.2f 格）' % (TSPAN / 1024) if baked else '原图切的 16 张（一个像素 %.2f 格；没找到 bake_ground）' % (TSPAN / 1024)))
    # 岩石 / 板岩（谷边的岩壁、陡坡）上不铺皮：那儿是 Roblox 体素的岩石（立面上一张从上往下拍的图会拉花，岩石材质反而好看）。
    #   材质图上离岩石几格（4 邻扩张）：0 = 岩石，1 = 挨着，2 = 更远。游戏里 Map.voxelSink 是同一条规则（自己或上下左右是岩石的不沉）
    M = mat_grid()
    rock = np.isin(M, (MAT_NAMES.index('Rock'), MAT_NAMES.index('Slate')))
    RD = np.where(rock, 0, np.where(_grow(rock, 1), 1, 2)).astype(np.int8)
    def rock_d(XX, ZZ):
        ix = np.clip(np.floor((XX + TN.VH) / 5.6).astype(int), 0, 1999); iz = np.clip(np.floor((ZZ + TN.VH) / 5.6).astype(int), 0, 1999)
        return RD[iz, ix]
    TILE, n = 560.0, SKIN_N
    step = TILE / n; size = n + 1
    meta = []; ntri_all = []; raised = 0; bits_all = []; ref = []
    rng = np.random.default_rng(20261219)
    for r in range(20):
        for c in range(20):
            x0, z0 = (c - 10) * TILE, (r - 10) * TILE
            XX, ZZ = np.meshgrid(x0 + step * np.arange(size), z0 + step * np.arange(size))
            F = G.terrain(XX, ZZ)
            D = rock_d(XX, ZZ)
            if not ((F > -0.8) & (D > 0)).any(): continue
            # 误差照真要导出的那张面算（地形 − 往下收的那一截）：岩石边上收的 0.5 / 1 格也算进去——不然平地上一个大三角形只要有一个角落在岩石上，
            #   整片都跟着塌下去（实测开阔地上最多塌 1.2 格，比沉下去的体素还低：一圈体素的草色从皮底下冒出来）
            #   岩石上的节点也照样算误差（整片都在岩石上的三角形导出时不要，不占面数）：原来岩石上的节点「差多少都不算」，岩壁脚下的大三角形
            #   就从草地直接搭到岩壁半腰上——实测脚下的皮悬在地面上面 5 格
            S = skin_y(F, XX, ZZ, D)
            El = rtin_errors(S)
            tol = SKIN_TOL
            while True:
                tris = np.array(rtin_mesh(El, n, tol), dtype=np.int64)
                Ff = F.reshape(-1); Df = D.reshape(-1)
                tris = tris[(Ff[tris] > -0.8).any(axis=1) & (Df[tris] > 0).any(axis=1)]   # 整片都在水下的、整片都在岩石上的不要
                if len(tris) <= 18000: break
                tol *= 1.3; raised += 1
            if len(tris) == 0: continue
            # 游戏里要问「皮在这一点多高」（车、履带印、焦痕落在皮上）：每块记下哪些节点切开了（误差比这一块最后用的门槛大），
            #   游戏照同一棵三角形树往下走到叶子、在三个顶点之间插值（MapVermilion.lua 的 skinMeshY）——和这里导出的网格是同一张
            bits_all.append(_rle_bits(np.array(El) > tol))
            e = 2.8
            gx = (G.terrain(XX + e, ZZ) - G.terrain(XX - e, ZZ)) / (2 * e); gz = (G.terrain(XX, ZZ + e) - G.terrain(XX, ZZ - e)) / (2 * e)
            Nv = np.stack([-gx, np.ones_like(gx), -gz], axis=-1); Nv /= np.linalg.norm(Nv, axis=-1, keepdims=True)
            Pv = np.stack([XX, S, ZZ], axis=-1).reshape(-1, 3); Nv = Nv.reshape(-1, 3)
            # 对照点（tools/mock/vermilion_ground_ref.lua）：这一块的三角形上随便取几点，游戏算出来的皮的高度要和它一样
            for k in rng.choice(len(tris), size=min(len(tris), 3), replace=False):
                w = rng.dirichlet((1.0, 1.0, 1.0)); q = (Pv[tris[k]] * w[:, None]).sum(axis=0)
                ref.append((float(q[0]), float(q[2]), float(q[1])))
            per = 20 // TG
            tr, tc = r // per, c // per
            u = (XX - (tc * TSPAN - TN.VH)) / TSPAN; v = (ZZ - (tr * TSPAN - TN.VH)) / TSPAN
            UVv = np.stack([np.clip(u, 0.5 / 1024, 1 - 0.5 / 1024), np.clip(v, 0.5 / 1024, 1 - 0.5 / 1024)], axis=-1).reshape(-1, 2)
            # 朝上的那一面：三角形的法线 y 分量为正（martini 给的顶点顺序在这套坐标里是哪一面，算一下，反了就翻）
            A, B, Cc = Pv[tris[:, 0]], Pv[tris[:, 1]], Pv[tris[:, 2]]
            up = np.cross(B - A, Cc - A)[:, 1] > 0
            tris = np.where(up[:, None], tris, tris[:, ::-1])
            # 裙边：块的四条边上的三角形边
            row, colm = tris // size, tris % size
            sk = []
            for k0, k1 in ((0, 1), (1, 2), (2, 0)):
                ra, ca, rb, cb = row[:, k0], colm[:, k0], row[:, k1], colm[:, k1]
                on = ((ra == 0) & (rb == 0)) | ((ra == n) & (rb == n)) | ((ca == 0) & (cb == 0)) | ((ca == n) & (cb == n))
                sk.append(np.stack([tris[on, k0], tris[on, k1]], axis=1))
            sk = np.concatenate(sk) if sk else np.zeros((0, 2), dtype=np.int64)
            nv = len(Pv)
            V = Pv; NN = Nv; U = UVv; I = tris
            if len(sk):
                ids = np.unique(sk.reshape(-1))
                low = {int(a): nv + k for k, a in enumerate(ids)}
                Vl = Pv[ids].copy(); Vl[:, 1] -= SKIN_SKIRT
                V = np.concatenate([Pv, Vl]); NN = np.concatenate([Nv, Nv[ids]]); U = np.concatenate([UVv, UVv[ids]])
                la = np.array([low[int(a)] for a in sk[:, 0]]); lb = np.array([low[int(b)] for b in sk[:, 1]])
                # 边 a → b 是朝上的三角形的一条边（逆着看是顺时针 / 逆时针无所谓：裙边两面都要看得见，正反各放一片）
                q1 = np.stack([sk[:, 1], sk[:, 0], la], axis=1); q2 = np.stack([sk[:, 1], la, lb], axis=1)
                I = np.concatenate([tris, q1, q2, q1[:, ::-1], q2[:, ::-1]])
            # 只留用到的顶点
            used = np.unique(I.reshape(-1)); remap = np.full(len(V), -1, dtype=np.int64); remap[used] = np.arange(len(used))
            V, NN, U, I = V[used], NN[used], U[used], remap[I]
            assert len(I) <= 20000, (c, r, len(I))
            name = '%02d_%02d' % (c, r)
            cc, ss = g.add('P_vpg__' + name, V.astype(np.float32), NN.astype(np.float32), U.astype(np.float32), I.astype(np.uint32), mats[(tr, tc)])
            assert max(ss) <= 2048.0, (name, ss)
            meta.append((name, cc, ss, len(I))); ntri_all.append(len(tris))
    nn, t = g.save(os.path.join(MODELS, 'vermilion_ground.glb'))
    a = np.array(ntri_all)
    print('   vermilion_ground.glb：%d 块、%d 个三角形（地面 %d；一块最少 %d、中位 %d、最多 %d；放宽了误差的 %d 次）、%.1f MB' % (
        nn, t, a.sum(), a.min(), np.median(a), a.max(), raised, os.path.getsize(os.path.join(MODELS, 'vermilion_ground.glb')) / 1e6))
    def f(v, nd=1): return lua_num(float(v), nd)
    with open(os.path.join(RS, 'VermilionGround.lua'), 'w', encoding='utf-8', newline='\n') as fo:
        fo.write(HEAD + '的地表皮（models/vermilion/vermilion_ground.glb，零件叫 P_vpg__<名字>）：{ 名字, 中心 x, y, z, 大小 x, y, z }。\n'
                 '--   带 Blender 那张 4096² 地表图的地面网格，照地形函数切的；客户端（VermilionView.lua）照这里的数摆。名字 = 列_行（200 米一块，从西北角数）\n'
                 '--   bits[i]：第 i 块的网格是怎么切的——129 × 129 个节点（一格 4.375 格，行 = z、列 = x，一行一行排）里哪些「切开了」，\n'
                 '--   0 / 1 交替的游程（先是 0 的）：一个字符一段（0～90；91 后面跟三个字符 = 更长的一段）。MapVermilion.lua 的 skinMeshY 照它算皮在一点的高度\n'
                 'return { tiles = {\n')
        for (name, c, s2, nt) in meta:
            fo.write('{"%s",%s,%s},\n' % (name, ','.join(f(v, 2) for v in c), ','.join(f(v, 2) for v in s2)))
        fo.write('}, bits = {\n')
        for b in bits_all: fo.write('"%s",\n' % b)
        fo.write('} }\n')
    print('   VermilionGround.lua：%d 块，切法表 %.0f KB' % (len(meta), sum(len(b) for b in bits_all) / 1e3))
    with open(os.path.join(ROOT, 'tools', 'mock', 'vermilion_ground_ref.lua'), 'w', encoding='utf-8', newline='\n') as fo:
        fo.write('-- 自动生成（tools/vermilion/build.py ground）：地表皮网格上的对照点 { x, z, y }——vermilion_ground.glb 的三角形上取的，\n'
                 '--   tools/mock/vermilionmap.lua 拿 Map.skinY 对\nreturn {\n')
        for (x, z, y) in ref: fo.write('{%s,%s,%s},\n' % (lua_num(x, 4), lua_num(z, 4), lua_num(y, 5)))
        fo.write('}\n')
    print('   vermilion_ground_ref.lua：%d 个对照点' % len(ref))

def step_minimap():
    from PIL import Image
    import io
    Image.MAX_IMAGE_PIXELS = None
    img = Image.open(os.path.join(CACHE, 'img_ground.png')).convert('RGB')
    assert img.size == (4096, 4096), img.size
    g = Glb()
    for r in range(4):
        for c in range(4):
            t = img.crop((c * 1024, r * 1024, (c + 1) * 1024, (r + 1) * 1024))
            b = io.BytesIO(); t.save(b, 'JPEG', quality=92, subsampling=0)
            key = 'vpsat%d%d' % (r, c)
            m = g.material(key, jpg=b.getvalue(), nearest=False, rough=1.0)
            Sz = 20.0 / GU
            X0, Z0 = c * 50 / GU, r * 50 / GU
            V = np.array([[X0 - Sz, 0, Z0 - Sz], [X0 + Sz, 0, Z0 - Sz], [X0 + Sz, 0, Z0 + Sz], [X0 - Sz, 0, Z0 + Sz]])
            N = np.tile(np.array([0, 1, 0.0]), (4, 1)); U = np.array([[0, 0], [1, 0], [1, 1], [0, 1.0]])
            g.add('N_%s__Body' % key, V, N, U, np.array([[0, 2, 1], [0, 3, 2]]), m)
    n, t = g.save(os.path.join(MODELS, 'vermilion_map.glb'))
    print('   vermilion_map.glb：%d 张、%.1f MB' % (n, os.path.getsize(os.path.join(MODELS, 'vermilion_map.glb')) / 1e6))

if 'far' in STEPS: print('远山'); step_far()
if 'ground' in STEPS: print('地表皮'); step_ground()
if 'minimap' in STEPS: print('小地图'); step_minimap()
