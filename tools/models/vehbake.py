# 地面载具的蒙皮重烘（用户 12-02「铠甲s1目前涂装很难看」）——给只有一张「调色板」贴图的原车模型重画一张真正的涂装贴图
#   毛病：铠甲-S1 的原模型（SanderWolf_）整车按调色板上色：512 的小图，每块漆一个像素，三角形的 UV 全缩在那个像素里，
#     而且主漆面（车体近一半、炮塔、炮、雷达）用的是贴图「角上」那个像素（UV 0, 1）——原作者按「最近点取样」设计。
#     Roblox 一律双线性 + 平铺 + 多级纹理：正好在角上取样，对角的橙色（示廓灯）、白圈、红点、仪表盘一起混进来，整车发橙褐、像生锈；
#     贴图没加载出来时的底色（ImportedTint，tint.py 按顶点取样）也是橙褐。
#   这里（不用 xatlas / embree，只要 numpy、scipy、pillow）：
#   1. 原贴图按「最近点」取每个三角形本来的颜色 → 分类：漆面、黑色件（底盘）、轮胎、轮毂 / 轮辋、跟踪雷达天线面、车里、灯……
#   2. 哪些面从外面看得见：球面上九十多个方向各渲一张正交图；从哪都看不见的（车里、夹层）不占贴图，UV 指到实心色块中央；
#      只从车底下看得见的密度打对折
#   3. 展 UV（分层投影）：这个模型是六千多个不相连的小零件拼的，按「相连」分块会碎成两万块。改成：每个面按法线分到 18 个方向之一
#      （6 个正方向 + 12 个斜方向），同一方向的面按真实位置一起投影；前面的面挡住后面的（投影重叠）就放进下一层。
#      每个方向每层里离得近的面连成一个岛，岛按外接矩形用「天际线」法装箱进 1024 × 1024（二分找最大密度）
#   4. 缝隙阴影：同样那些方向各渲一张深度图（阴影贴图），每个贴图像素查被不被车身自己挡住（四点 PCF），按余弦加权
#   5. 漆面：俄军三色迷彩（4BO 保护绿底 + 沙黄 + 黑，斜向的大块色块，喷涂的软边），世界坐标里取噪声，面与面之间连得上；
#      下半截、轮胎上的尘土，朝上的面落一层薄灰，竖直面上的淡淡污迹，细颗粒；金属度 / 粗糙度一张（漆面哑光、灯玻璃光滑、轮胎最糙）
#   6. 写回 GLB：节点名、块数、三角形数都不变（只多了 UV 接缝处的顶点），一种新材质（双面，同原来），原调色板贴图删掉。
#      改完跑 python3 -I tools/models/tint.py（贴图没出来时的底色），用户在 Studio 里重导这个 GLB
#   用法（仓库根目录）：python3 -I tools/models/vehbake.py <键，如 pantsir> [src=原 GLB] [out=输出 GLB，默认覆盖原 GLB] [preview=<目录>]
#     原 GLB 已经烘过（没有调色板贴图）就不动；preview：写出新贴图、改之前 / 之后的效果图（改之前的按 Roblox 的取样方式模拟）
import io, os, sys, time
import numpy as np
from PIL import Image
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glbfix   # noqa: E402
from skinbake import raster, dilate, vnoise, hash3   # noqa: E402
from doorbay import put   # noqa: E402

S = 2.8   # 1 米多少格（模型坐标是格）

CLS = ['paint', 'hub', 'frame', 'tyre', 'dish', 'dgrey', 'plate', 'seat', 'lamp', 'amber', 'red']
C = {k: i for i, k in enumerate(CLS)}
LAMPS = ('lamp', 'amber', 'red')

SPEC = {
    'pantsir': {
        'glb': 'models/veh/pantsir.glb', 'res': 1024, 'mr': 512, 'name': 'V_pantsir_skin',
        # 俄军三色迷彩（sRGB）：4BO 保护绿、沙黄、黑；面积比例约 50 / 28 / 22；色块沿车身斜着（侧面看前低后高 28°）
        'camo': {'green': (76, 88, 56), 'sand': (158, 142, 104), 'black': (38, 39, 35), 'sandF': 0.28, 'blackF': 0.22,
                 'ang': 28, 'sandL': 2.1, 'sandW': 0.85, 'blackL': 1.5, 'blackW': 0.55, 'warp': 0.35, 'soft': 0.03},   # soft：喷涂的软边（噪声单位，约两三个像素）
        # 别的类：底色（sRGB）、粗糙度
        'base': {'hub': (74, 86, 55), 'frame': (42, 44, 39), 'tyre': (31, 31, 30), 'dish': (62, 68, 58), 'dgrey': (58, 58, 56),
                 'plate': (36, 36, 36), 'lamp': (226, 226, 216), 'amber': (232, 128, 32), 'red': (176, 32, 26)},
        'rough': {'paint': 0.7, 'hub': 0.7, 'frame': 0.74, 'tyre': 0.93, 'dish': 0.55, 'dgrey': 0.78, 'plate': 0.6, 'seat': 0.86,
                  'lamp': 0.12, 'amber': 0.2, 'red': 0.2},
        'dust': (146, 130, 100), 'dustH': 1.1, 'dustK': 0.55,   # 尘土色、从地面往上多高（米）、地面处最多盖住几成
        'wheel': 'W0', 'hubR': 0.5,   # 名字带 W0 的块是车轮；到轮轴的距离 < 0.5 倍半径的是轮辋（刷漆）
        'turret': 'Turret',           # 炮塔上深灰的那块是跟踪雷达天线面
    },
}


def srgb2lin(c):
    c = np.asarray(c, np.float64)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def lin2srgb(c):
    c = np.clip(np.asarray(c, np.float64), 0, None)
    return np.where(c <= 0.0031308, 12.92 * c, 1.055 * c ** (1 / 2.4) - 0.055)


def png(arr):
    b = io.BytesIO()
    Image.fromarray(np.clip(np.round(arr), 0, 255).astype(np.uint8), 'RGB').save(b, 'PNG', optimize=True)
    return b.getvalue()


def gnoise(q, seed):
    """三维梯度噪声（Perlin 式，五次过渡）：q 以格子为单位 → 约 [-1, 1]。值噪声在平面上切出来是一块块方的，这个圆润"""
    i = np.floor(q).astype(np.int64)
    f = q - i
    u = f * f * f * (f * (f * 6 - 15) + 10)
    out = 0.0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                a, b, c = i[:, 0] + dx, i[:, 1] + dy, i[:, 2] + dz
                th = hash3(a + seed * 1013, b, c) * (2 * np.pi)
                z = hash3(a + seed * 1013 + 7, b + 11, c + 13) * 2 - 1
                r = np.sqrt(1 - z * z)
                g = r * np.cos(th) * (f[:, 0] - dx) + r * np.sin(th) * (f[:, 1] - dy) + z * (f[:, 2] - dz)
                w = (u[:, 0] if dx else 1 - u[:, 0]) * (u[:, 1] if dy else 1 - u[:, 1]) * (u[:, 2] if dz else 1 - u[:, 2])
                out = out + w * g
    return out * 1.6


def _rot(seed):
    """一个固定的随机转动：噪声的格子别和车身的面对齐"""
    rng = np.random.default_rng(seed)
    q, _ = np.linalg.qr(rng.normal(size=(3, 3)))
    return q


def fbm(q, seed):
    """三层梯度噪声，每层格子转一个角度"""
    out, amp, tot = 0.0, 1.0, 0.0
    for o in range(3):
        out = out + amp * gnoise((q @ _rot(seed * 10 + o).T) * (2 ** o) + o * 5.17, seed + o)
        tot += amp
        amp *= 0.5
    return out / tot


# ---------------------------------------------------------------- 光栅化（深度图、效果图、覆盖测试共用）

def fragments(X, Y, W, H, bary=True):
    """三角形的像素坐标 X, Y（(F,3)；像素中心在 +0.5）→ 覆盖了哪些像素：三角形号、px、py、（重心坐标）"""
    x0 = np.clip(np.floor(X.min(1) - 0.5).astype(np.int64), 0, W - 1)
    x1 = np.clip(np.ceil(X.max(1) - 0.5).astype(np.int64), 0, W - 1)
    y0 = np.clip(np.floor(Y.min(1) - 0.5).astype(np.int64), 0, H - 1)
    y1 = np.clip(np.ceil(Y.max(1) - 0.5).astype(np.int64), 0, H - 1)
    vis = (X.max(1) >= 0) & (X.min(1) <= W) & (Y.max(1) >= 0) & (Y.min(1) <= H)
    den = (Y[:, 1] - Y[:, 2]) * (X[:, 0] - X[:, 2]) + (X[:, 2] - X[:, 1]) * (Y[:, 0] - Y[:, 2])
    ok = vis & (np.abs(den) > 1e-12)
    bw, bh = x1 - x0 + 1, y1 - y0 + 1
    T, PX, PY, B = [], [], [], []

    def frag(idx, gw, gh):
        gx, gy = np.meshgrid(np.arange(gw), np.arange(gh))
        gx, gy = gx.ravel(), gy.ravel()
        px = x0[idx, None] + gx[None, :]
        py = y0[idx, None] + gy[None, :]
        cx, cy = px + 0.5, py + 0.5
        Xa, Ya = X[idx], Y[idx]
        d = den[idx][:, None]
        l0 = ((Ya[:, 1, None] - Ya[:, 2, None]) * (cx - Xa[:, 2, None]) + (Xa[:, 2, None] - Xa[:, 1, None]) * (cy - Ya[:, 2, None])) / d
        l1 = ((Ya[:, 2, None] - Ya[:, 0, None]) * (cx - Xa[:, 2, None]) + (Xa[:, 0, None] - Xa[:, 2, None]) * (cy - Ya[:, 2, None])) / d
        l2 = 1 - l0 - l1
        inside = (l0 >= -1e-5) & (l1 >= -1e-5) & (l2 >= -1e-5) & (px <= x1[idx, None]) & (py <= y1[idx, None])
        r, c = np.nonzero(inside)
        if not len(r):
            return
        T.append(idx[r])
        PX.append(px[r, c])
        PY.append(py[r, c])
        if bary:
            B.append(np.stack([l0[r, c], l1[r, c], l2[r, c]], 1).astype(np.float32))

    # 按外接框大小分桶（向上取到 4 的倍数），一桶一起算；特别大的一个一个算
    sx = np.ceil(bw / 4).astype(np.int64) * 4
    sy = np.ceil(bh / 4).astype(np.int64) * 4
    small = ok & (sx <= 64) & (sy <= 64)
    for k in np.unique(sx[small] * 1000 + sy[small]):
        gw, gh = int(k // 1000), int(k % 1000)
        idx = np.nonzero(small & (sx == gw) & (sy == gh))[0]
        step = max(1, 3000000 // (gw * gh))
        for s0 in range(0, len(idx), step):
            frag(idx[s0:s0 + step], gw, gh)
    for i in np.nonzero(ok & ~small)[0]:
        frag(np.array([i]), int(bw[i]), int(bh[i]))
    if not T:
        e = np.zeros(0, np.int64)
        return e, e, e, (np.zeros((0, 3), np.float32) if bary else None)
    return np.concatenate(T), np.concatenate(PX), np.concatenate(PY), (np.concatenate(B) if bary else None)


def zbuf(V, W, H):
    """V：(F,3,3)，每个角 (x 像素, y 像素, 深度：小的近)。返回每个像素最近的三角形（-1 空）、深度、重心坐标"""
    t, px, py, b = fragments(V[:, :, 0], V[:, :, 1], W, H)
    fid = np.full(H * W, -1, np.int64)
    depth = np.full(H * W, np.inf, np.float32)
    bary = np.zeros((H * W, 3), np.float32)
    if len(t):
        pix = py * W + px
        dep = (b * V[t, :, 2]).sum(1)
        o = np.lexsort((dep, pix))
        first = np.ones(len(o), bool)
        first[1:] = pix[o][1:] != pix[o][:-1]
        sel = o[first]
        fid[pix[sel]] = t[sel]
        depth[pix[sel]] = dep[sel]
        bary[pix[sel]] = b[sel]
    return fid.reshape(H, W), depth.reshape(H, W), bary.reshape(H, W, 3)


def view_basis(d):
    """看的方向 d（从相机指向物体）→ 屏幕右、屏幕上、前（单位向量）"""
    f = d / np.linalg.norm(d)
    up = np.array([0.0, 1.0, 0.0]) if abs(f[1]) < 0.95 else np.array([0.0, 0.0, -1.0])
    r = np.cross(up, f)
    r /= np.linalg.norm(r)
    u = np.cross(f, r)
    return r, u, f


def project(P, d, ppu, W, H, c):
    """世界坐标 → 正交视图的像素坐标、深度（沿 d，越小越近）。ppu：每格多少像素，c：画面中心对准的点"""
    r, u, f = view_basis(d)
    q = P - c
    return np.stack([q @ r * ppu + W / 2, -(q @ u) * ppu + H / 2, q @ f], -1)


def fib_dirs(n):
    """球面上大致均匀的 n 个方向"""
    i = np.arange(n) + 0.5
    y = 1 - 2 * i / n
    r = np.sqrt(1 - y * y)
    th = np.pi * (3 - np.sqrt(5)) * i
    return np.stack([r * np.cos(th), y, r * np.sin(th)], 1)


def dirs18():
    D = []
    for a in range(3):
        for s in (1.0, -1.0):
            v = np.zeros(3)
            v[a] = s
            D.append(v)
    for a, b in ((0, 1), (0, 2), (1, 2)):
        for sa in (1.0, -1.0):
            for sb in (1.0, -1.0):
                v = np.zeros(3)
                v[a], v[b] = sa, sb
                D.append(v / np.sqrt(2))
    return np.array(D)


def basis(d):
    a = np.array([0.0, 1.0, 0.0]) if abs(d[1]) < 0.9 else np.array([0.0, 0.0, 1.0])
    t = np.cross(a, d)
    t /= np.linalg.norm(t)
    return t, np.cross(d, t)


# ---------------------------------------------------------------- 读模型、分类

class Model:
    pass


def load(path):
    J, BIN = glbfix.read(path)
    Wm = glbfix.world_mats(J)
    M = Model()
    M.J, M.BIN, M.prims = J, BIN, []
    for ni, nd in enumerate(J['nodes']):
        if 'mesh' not in nd or ni not in Wm:
            continue
        T = Wm[ni]
        for pr in J['meshes'][nd['mesh']]['primitives']:
            att = pr['attributes']
            P = glbfix.acc_read(J, BIN, att['POSITION']).astype(np.float64) @ T[:3, :3].T + T[:3, 3]
            UV = glbfix.acc_read(J, BIN, att['TEXCOORD_0']).astype(np.float64) if 'TEXCOORD_0' in att else None
            I = glbfix.acc_read(J, BIN, pr['indices']).astype(np.int64).reshape(-1, 3)
            M.prims.append({'node': ni, 'name': nd.get('name', ''), 'pr': pr, 'P': P, 'UV': UV, 'I': I})
    return M


def palette_image(M):
    """原模型的调色板贴图（只认一张）；没有就是烘过了"""
    J, BIN = M.J, M.BIN
    for pm in M.prims:
        mat = J['materials'][pm['pr']['material']] if pm['pr'].get('material') is not None else {}
        bt = mat.get('pbrMetallicRoughness', {}).get('baseColorTexture')
        if bt is not None and pm['UV'] is not None:
            src = J['textures'][bt['index']]['source']
            bv = J['bufferViews'][J['images'][src]['bufferView']]
            o = bv.get('byteOffset', 0)
            return np.asarray(Image.open(io.BytesIO(bytes(BIN[o:o + bv['byteLength']]))).convert('RGB'), np.float64)
    return None


def palette_colors(M, im):
    """每个三角形本来的颜色（sRGB 0–255）：原贴图按最近点、钳在图内取样（原作者的本意）"""
    h, w = im.shape[:2]
    for pm in M.prims:
        c = pm['UV'][pm['I']].mean(1)
        px = np.clip(np.floor(c[:, 0] * w).astype(np.int64), 0, w - 1)
        py = np.clip(np.floor(c[:, 1] * h).astype(np.int64), 0, h - 1)
        pm['pal'] = im[py, px]


def classify(M, spec):
    """调色板颜色 → 类；车轮按到轮轴的距离分轮辋 / 轮胎，车体上挨着车轮的深灰圆盘是轮毂盖，炮塔上的深灰是跟踪雷达天线面"""
    wheels = []
    for pm in M.prims:
        if spec['wheel'] in pm['name']:
            P = pm['P']
            c = (P.min(0) + P.max(0)) / 2
            wheels.append((c, np.hypot(P[:, 1] - c[1], P[:, 2] - c[2]).max(), np.ptp(P[:, 0]) / 2))
    for pm in M.prims:
        pal = pm['pal']
        r, g, b = pal[:, 0], pal[:, 1], pal[:, 2]
        mx, mn = pal.max(1), pal.min(1)
        k = np.full(len(pal), C['frame'])
        grey = mx - mn <= 8
        k[grey & (mx > 45) & (mx <= 58)] = C['dgrey']
        k[grey & (mx > 58) & (mx <= 80)] = C['plate']
        k[(mx >= 100) & (mx <= 175)] = C['seat']
        k[(g - r >= 5) & (g - b >= 5) & (mx < 100)] = C['paint']
        k[mn > 195] = C['lamp']
        k[(r > 150) & (b < 60) & (g > 60)] = C['amber']
        k[(r > 120) & (g < 60)] = C['red']
        cen = pm['P'][pm['I']].mean(1)
        if spec['wheel'] in pm['name']:
            c, R, _ = min(wheels, key=lambda w: np.linalg.norm(w[0] - cen.mean(0)))
            rd = np.hypot(cen[:, 1] - c[1], cen[:, 2] - c[2]) / R
            k = np.where(rd < spec['hubR'], C['hub'], C['tyre'])
        else:
            for c, R, hw in wheels:   # 车体上挨着车轮的深灰 / 黑色圆盘：轮毂盖（不跟着轮子转的那块）
                near = (np.hypot(cen[:, 1] - c[1], cen[:, 2] - c[2]) < 0.45 * R) & (np.abs(cen[:, 0] - c[0]) < hw + 0.6)
                k[near & ((k == C['dgrey']) | (k == C['frame']))] = C['hub']
            if spec['turret'] in pm['name']:
                k[k == C['dgrey']] = C['dish']
        pm['cls'] = k


# ---------------------------------------------------------------- 看得见吗、分层投影展 UV、装箱

def visibility(T, dirs, ppu, c, Rb):
    """每个面：从上方 / 侧面看得见、只从车底下看得见、最多露出几成（各个方向里看得见的像素 / 它投影的面积，取最大）"""
    n = len(T)
    up = np.zeros(n, bool)
    dn = np.zeros(n, bool)
    frac = np.zeros(n)
    W = H = int(np.ceil(2 * Rb * ppu)) + 4
    P = T.reshape(-1, 3)
    for w in dirs:   # w：从车指向相机
        V = project(P, -w, ppu, W, H, c).reshape(-1, 3, 3)
        fid = zbuf(V, W, H)[0]
        cnt = np.bincount(fid[fid >= 0], minlength=n)
        seen = cnt > 0
        if w[1] >= -0.25:
            up |= seen
        else:
            dn |= seen
        ap = 0.5 * np.abs((V[:, 1, 0] - V[:, 0, 0]) * (V[:, 2, 1] - V[:, 0, 1]) - (V[:, 2, 0] - V[:, 0, 0]) * (V[:, 1, 1] - V[:, 0, 1]))
        fr = np.where(ap >= 3, cnt / np.maximum(ap, 1e-9), seen.astype(np.float64))   # 投影不到 3 个像素的：看得见就算全露
        frac = np.maximum(frac, np.clip(fr, 0, 1))
    return up, dn & ~up, frac


def assign_layers(T, Nf, faces, D, s0):
    """faces 按法线分到 D 里最近的方向；同一方向按离相机由近到远，投影和已经放下的面重叠就放下一层"""
    di = np.argmax(Nf[faces] @ D.T, axis=1)
    dirOf = np.full(len(T), -1)
    layOf = np.full(len(T), -1)
    for k in range(len(D)):
        fs = faces[di == k]
        if not len(fs):
            continue
        t, b = basis(D[k])
        Q = T[fs]
        X, Y = Q @ t * s0, Q @ b * s0
        X, Y = X - X.min() + 2, Y - Y.min() + 2
        Wg, Hg = int(np.ceil(X.max())) + 3, int(np.ceil(Y.max())) + 3
        tri, px, py, _ = fragments(X, Y, Wg, Hg, bary=False)
        pix = py * Wg + px
        o = np.argsort(tri, kind='stable')
        tri, pix = tri[o], pix[o]
        ar = np.arange(len(fs))
        st, en = np.searchsorted(tri, ar), np.searchsorted(tri, ar, 'right')
        cpx = np.clip(np.floor(X.mean(1)).astype(np.int64), 0, Wg - 1) + Wg * np.clip(np.floor(Y.mean(1)).astype(np.int64), 0, Hg - 1)
        grids = []
        lay = np.zeros(len(fs), np.int64)
        for j in np.argsort(-(Q.mean(1) @ D[k]), kind='stable'):
            pp = pix[st[j]:en[j]]
            if len(pp) == 0:
                pp = cpx[j:j + 1]
            L = 0
            while True:
                if L == len(grids):
                    grids.append(np.zeros(Wg * Hg, bool))
                ov = np.count_nonzero(grids[L][pp])
                if ov == 0 or (ov <= 1 and len(pp) >= 6):
                    break
                L += 1
            grids[L][pp] = True
            lay[j] = L
        dirOf[fs] = k
        layOf[fs] = lay
    return dirOf, layOf


def make_islands(T, faces, dirOf, layOf, impOf, D, s0, gap):
    """同方向、同层、同密度档的面：投影后相隔 < gap 格的连成一个岛。返回 每面岛号、岛的列表 {t, b, u0, v0, wu, wv, imp}"""
    isl = np.full(len(T), -1)
    out = []
    key = dirOf * 100000 + layOf * 10 + impOf
    for kk in np.unique(key[faces]):
        fs = faces[key[faces] == kk]
        k, imp = int(kk // 100000), int(kk % 10)
        t, b = basis(D[k])
        Q = T[fs]
        U, V = Q @ t, Q @ b
        X, Y = (U - U.min()) * s0 + 2, (V - V.min()) * s0 + 2
        Wg, Hg = int(np.ceil(X.max())) + 3, int(np.ceil(Y.max())) + 3
        tri, px, py, _ = fragments(X, Y, Wg, Hg, bary=False)
        grid = np.zeros((Hg, Wg), bool)
        grid[py, px] = True
        cx = np.clip(np.floor(X.mean(1)).astype(np.int64), 0, Wg - 1)
        cy = np.clip(np.floor(Y.mean(1)).astype(np.int64), 0, Hg - 1)
        grid[cy, cx] = True
        g2 = ndimage.binary_dilation(grid, iterations=max(1, int(round(gap * s0))))
        lab, nl = ndimage.label(g2)
        fl = lab[cy, cx] - 1
        order = np.argsort(fl, kind='stable')
        sfl = fl[order]
        st = np.r_[0, np.nonzero(sfl[1:] != sfl[:-1])[0] + 1]
        en = np.r_[st[1:], len(sfl)]
        for s_, e_ in zip(st, en):
            m = order[s_:e_]
            uu, vv = U[m], V[m]
            isl[fs[m]] = len(out)
            out.append({'t': t, 'b': b, 'u0': uu.min(), 'v0': vv.min(), 'wu': np.ptp(uu), 'wv': np.ptp(vv), 'imp': imp})
    return isl, out


def island_local(T, isl, isles):
    """每个面三个角在它那个岛里的平面坐标（格，从岛的左下角量）"""
    tI = np.array([i['t'] for i in isles])
    bI = np.array([i['b'] for i in isles])
    u0 = np.array([i['u0'] for i in isles])
    v0 = np.array([i['v0'] for i in isles])
    fs = np.nonzero(isl >= 0)[0]
    k = isl[fs]
    U = np.einsum('fjc,fc->fj', T[fs], tI[k]) - u0[k, None]
    V = np.einsum('fjc,fc->fj', T[fs], bI[k]) - v0[k, None]
    return fs, k, U, V


def island_masks(fs, k, U, V, kpx, wu, wv, pad):
    """每个岛在密度 kpx（像素 / 格，每岛一个）下占的像素（覆盖的像素 + 每个角、重心所在的像素，再膨胀 pad 圈）。
       返回 掩码列表、每个面三个角在岛里的像素坐标"""
    nI = len(wu)
    Wi = (np.ceil(wu * kpx) + 2 * pad + 3).astype(np.int64)
    Hi = (np.ceil(wv * kpx) + 2 * pad + 3).astype(np.int64)
    X = U * kpx[k, None] + pad + 1
    Y = V * kpx[k, None] + pad + 1
    ox = np.r_[0, np.cumsum(Wi)[:-1]]
    tri, px, py, _ = fragments(X + ox[k, None], Y, int(Wi.sum()), int(Hi.max()), bary=False)
    ii = k[tri]
    lx, ly = px - ox[ii], py
    # 角、重心所在的像素也算（细长的三角形一个像素中心都不盖，也得给它留地方）
    cx = np.concatenate([X, X.mean(1, keepdims=True)], 1)
    cy = np.concatenate([Y, Y.mean(1, keepdims=True)], 1)
    ii = np.concatenate([ii, np.repeat(k, 4)])
    lx = np.concatenate([lx, np.clip(np.floor(cx).astype(np.int64).ravel(), 0, None)])
    ly = np.concatenate([ly, np.clip(np.floor(cy).astype(np.int64).ravel(), 0, None)])
    o = np.argsort(ii, kind='stable')
    ii, lx, ly = ii[o], lx[o], ly[o]
    st = np.searchsorted(ii, np.arange(nI))
    en = np.searchsorted(ii, np.arange(nI), 'right')
    st3 = ndimage.generate_binary_structure(2, 2)
    masks = []
    for i in range(nI):
        m = np.zeros((Hi[i], Wi[i]), bool)
        m[np.clip(ly[st[i]:en[i]], 0, Hi[i] - 1), np.clip(lx[st[i]:en[i]], 0, Wi[i] - 1)] = True
        masks.append(ndimage.binary_dilation(m, st3, iterations=pad) if pad else m)
    return masks, X, Y


def tetris(masks, res):
    """俄罗斯方块式装箱：每列记着最低的占用行，岛按每列的上沿 / 下沿往上「落」，凹进去的地方能被下一个岛的凸出填上；
       试正放、转置两种，取落得最高（岛的最低点最小）的位置。返回 每岛左上角、转没转；装不下返回 None"""
    sky = np.zeros(res, np.int64)
    n = len(masks)
    pos = np.zeros((n, 2), np.int64)
    rot = np.zeros(n, bool)
    BIG = 1 << 30
    size = np.array([max(m.shape) for m in masks])
    area = np.array([m.sum() for m in masks])
    for i in np.lexsort((-area, -size)):
        best = None
        for r in (False, True):
            m = masks[i].T if r else masks[i]
            h, w = m.shape
            if w > res or h > res:
                continue
            cols = m.any(0)
            tp = np.where(cols, m.argmax(0), BIG)
            bp = np.where(cols, h - m[::-1].argmax(0), 0)
            y = np.maximum((np.lib.stride_tricks.sliding_window_view(sky, w) - tp).max(1), 0)
            bot = y + bp.max()
            x = int(np.argmin(bot))
            if bot[x] <= res and (best is None or bot[x] < best[0]):
                best = (int(bot[x]), x, int(y[x]), r, bp, cols, w)
        if best is None:
            return None
        _, x, y, r, bp, cols, w = best
        seg = sky[x:x + w]
        sky[x:x + w] = np.where(cols, np.maximum(seg, y + bp), seg)
        pos[i] = (x, y)
        rot[i] = r
    return pos, rot


def pack(T, isl, isles, fac, nsw, res, pad, log=print):
    """岛按真实形状装进 res × res（密度 s 像素 / 格 × 每岛的系数 fac），另加 nsw 个 20 × 20 的实心色块；二分找最大的 s。
       返回 s、每个面三个角的贴图像素坐标（看不见的面不管）、色块左上角"""
    fs, k, U, V = island_local(T, isl, isles)
    wu = np.array([i['wu'] for i in isles])
    wv = np.array([i['wv'] for i in isles])
    f = fac[np.array([i['imp'] for i in isles])]
    # 估一个起点：投影面积（含系数）占七成
    pa = 0.5 * np.abs((U[:, 1] - U[:, 0]) * (V[:, 2] - V[:, 0]) - (U[:, 2] - U[:, 0]) * (V[:, 1] - V[:, 0])) * f[k] ** 2
    s_est = np.sqrt(0.7 * res * res / max(pa.sum(), 1e-9))
    lo, hi, best = 0.3 * s_est, 1.2 * s_est, None
    sw = [np.ones((20, 20), bool)] * nsw
    t0 = time.time()
    for it in range(9):
        mid = (lo + hi) / 2 if it else 0.6 * s_est
        masks, X, Y = island_masks(fs, k, U, V, mid * f, wu, wv, pad)
        r = tetris(masks + sw, res)
        if r is None:
            hi = mid
        else:
            lo, best = mid, (r, X, Y, sum(m.sum() for m in masks))
        log('      装箱 %.2f 像素 / 格：%s（%.0f 秒）' % (mid, '装下' if r else '装不下', time.time() - t0))
    (pos, rot), X, Y, used = best
    nI = len(isles)
    px, py = pos[:nI, 0][k], pos[:nI, 1][k]
    rk = rot[:nI][k][:, None]
    uv = np.zeros((len(T), 3, 2))
    uv[fs, :, 0] = px[:, None] + np.where(rk, Y, X)
    uv[fs, :, 1] = py[:, None] + np.where(rk, X, Y)
    return lo, uv, pos[nI:], used


# ---------------------------------------------------------------- 烘：缝隙阴影、涂装

def ao_bake(Pt, Nt, T, dirs, ppu, c, Rb, log=print):
    """每个贴图像素的天空可见度（只算车身自己挡）：每个方向一张深度图，四点 PCF，按余弦加权"""
    W = H = int(np.ceil(2 * Rb * ppu)) + 4
    acc = np.zeros(len(Pt))
    wsum = np.zeros(len(Pt))
    P = T.reshape(-1, 3)
    px = 1.0 / ppu
    t0 = time.time()
    for n, w in enumerate(dirs):
        cw = Nt @ w
        m = np.nonzero(cw > 0.02)[0]
        if not len(m):
            continue
        depth = zbuf(project(P, -w, ppu, W, H, c).reshape(-1, 3, 3), W, H)[1]
        q = project(Pt[m] + Nt[m] * 0.05, -w, ppu, W, H, c)
        tanv = np.sqrt(np.clip(1 - cw[m] ** 2, 0, 1)) / cw[m]
        bias = 0.04 + px * np.minimum(tanv, 6.0)
        x, y = q[:, 0] - 0.5, q[:, 1] - 0.5
        x0, y0 = np.floor(x).astype(np.int64), np.floor(y).astype(np.int64)
        fx, fy = x - x0, y - y0
        vis = np.zeros(len(m))
        for dx, dy, wt in ((0, 0, (1 - fx) * (1 - fy)), (1, 0, fx * (1 - fy)), (0, 1, (1 - fx) * fy), (1, 1, fx * fy)):
            xi, yi = np.clip(x0 + dx, 0, W - 1), np.clip(y0 + dy, 0, H - 1)
            vis += wt * (q[:, 2] <= depth[yi, xi] + bias)
        acc[m] += cw[m] * vis
        wsum[m] += cw[m]
        if n % 24 == 23:
            log('      缝隙阴影 %d / %d 个方向（%.0f 秒）' % (n + 1, len(dirs), time.time() - t0))
    return acc / np.maximum(wsum, 1e-9)


def camo_fields(Pm, cs):
    """两张噪声：沙黄、黑。坐标沿车身斜着拉长（侧面看前低后高），再扭一扭（不那么规整）"""
    a = np.radians(cs['ang'])
    L = np.array([0.0, np.sin(a), np.cos(a)])
    Mv = np.array([0.0, np.cos(a), -np.sin(a)])
    X = np.array([1.0, 0, 0])
    warp = np.stack([gnoise(Pm @ _rot(31).T / 1.3, 31), gnoise(Pm @ _rot(32).T / 1.3, 32), gnoise(Pm @ _rot(33).T / 1.3, 33)], 1) * cs['warp']
    Q = Pm + warp
    sand = fbm(np.stack([Q @ L / cs['sandL'], Q @ Mv / cs['sandW'], Q @ X / cs['sandW']], 1), 41)
    black = fbm(np.stack([Q @ L / cs['blackL'], Q @ Mv / cs['blackW'], Q @ X / cs['blackW']], 1) + 17.3, 45)
    return sand, black


def smooth(a, e0, e1):
    t = np.clip((a - e0) / max(e1 - e0, 1e-9), 0, 1)
    return t * t * (3 - 2 * t)


def shade(spec, cls, pal, P, N, ao, thr=None):
    """每个贴图像素的底色（线性）、粗糙度。thr：迷彩的两个门限（按漆面的分位数定；None 就现算）"""
    cs = spec['camo']
    Pm = P / S
    col = np.zeros((len(P), 3))
    for k, v in spec['base'].items():
        m = cls == C[k]
        col[m] = srgb2lin(np.array(v) / 255.0)
    m = cls == C['seat']
    col[m] = srgb2lin(pal[m] / 255.0) * 0.6
    paint = cls == C['paint']
    sandN, blackN = camo_fields(Pm, cs)
    if thr is None:
        tb = np.quantile(blackN[paint], 1 - cs['blackF'])
        ts = np.quantile(sandN[paint & (blackN <= tb)], 1 - cs['sandF'] / (1 - cs['blackF']))
        thr = (ts, tb)
    ts, tb = thr
    e = cs['soft']
    wb = smooth(blackN, tb - e, tb + e)
    ws = smooth(sandN, ts - e, ts + e) * (1 - wb)
    g, sa, bk = (srgb2lin(np.array(cs[k]) / 255.0) for k in ('green', 'sand', 'black'))
    camo = g * (1 - wb - ws)[:, None] + sa * ws[:, None] + bk * wb[:, None]
    col[paint] = camo[paint]
    rough = np.array([spec['rough'][k] for k in CLS])[cls]
    # 尘土：下半截（离地 dustH 米以内越低越多）、轮胎整个一层、朝上的面一层薄灰；灯不落灰
    lamp = np.isin(cls, [C[k] for k in LAMPS])
    low = np.clip(1 - Pm[:, 1] / spec['dustH'], 0, 1) ** 1.6
    patchy = 0.55 + 0.45 * vnoise(Pm, 0.35, 51)
    kd = spec['dustK'] * low * patchy
    # 轮胎：整个一层薄灰，最多四成半（原来跟着下半截的尘土一起最多五成多，看着发黄）
    kd = np.where(cls == C['tyre'], np.clip(np.maximum(kd * 0.7, 0.2 * (0.75 + 0.25 * vnoise(Pm, 0.2, 52))), 0, 0.45), kd)
    kd = kd + 0.14 * np.clip((N[:, 1] - 0.55) * 2.2, 0, 1) * (0.45 + 0.55 * np.clip(vnoise(Pm, 0.6, 53) + 0.5, 0, 1))
    kd = np.clip(np.where(lamp, 0, kd), 0, 0.85)
    dust = srgb2lin(np.array(spec['dust']) / 255.0)
    col = col * (1 - kd)[:, None] + dust * kd[:, None]
    rough = np.clip(rough + 0.22 * kd * (~lamp), 0, 1)
    # 竖直面上顺着往下的淡污迹、细颗粒
    vert = np.abs(N[:, 1]) < 0.35
    st = np.clip(vnoise(Pm * np.array([5.0, 0.22, 5.0]), 1.0, 61), 0, 1)
    col *= (1 - 0.09 * st * (vert & ~lamp))[:, None]
    col *= (1 + 0.035 * vnoise(Pm, 0.035, 71) * ~lamp)[:, None]
    # 缝隙阴影
    aoK = np.where(lamp, 0.3, 0.8)
    col *= (1 - aoK * (1 - ao))[:, None]
    return col, rough, thr


# ---------------------------------------------------------------- 写 GLB

def write_glb(M, path, faceUV, colImg, mrImg, name, log=print):
    J, BIN = M.J, M.BIN

    def add_image(data, nm):
        while len(BIN) % 4:
            BIN.append(0)
        J['bufferViews'].append({'buffer': 0, 'byteOffset': len(BIN), 'byteLength': len(data)})
        BIN.extend(data)
        J['images'].append({'bufferView': len(J['bufferViews']) - 1, 'mimeType': 'image/png', 'name': nm})
        J['samplers'].append({'magFilter': 9729, 'minFilter': 9987, 'wrapS': 33071, 'wrapT': 33071})
        J['textures'].append({'source': len(J['images']) - 1, 'sampler': len(J['samplers']) - 1})
        return len(J['textures']) - 1
    J['images'], J['textures'], J['samplers'] = [], [], []
    tC = add_image(png(colImg), name)
    tM = add_image(png(mrImg), name + '_mr')
    J['materials'] = [{'name': name, 'doubleSided': True,
                       'pbrMetallicRoughness': {'baseColorTexture': {'index': tC}, 'metallicRoughnessTexture': {'index': tM},
                                                'baseColorFactor': [1, 1, 1, 1], 'metallicFactor': 1, 'roughnessFactor': 1}}]
    nv0 = nv1 = 0
    for pm, uv in zip(M.prims, faceUV):
        pr = pm['pr']
        I = pm['I']
        q = np.round(uv.reshape(-1, 2) * 1048576).astype(np.int64)
        key = np.stack([I.ravel(), q[:, 0], q[:, 1]], 1)
        uk, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
        inv = inv.ravel()
        src = uk[:, 0]
        newUV = uv.reshape(-1, 2)[first].astype(np.float32)
        att = pr['attributes']
        nv0 += len(pm['P'])
        nv1 += len(uk)
        for a in list(att):
            arr = glbfix.acc_read(J, BIN, att[a])
            arr = newUV if a == 'TEXCOORD_0' else arr[src]
            comp, typ = J['accessors'][att[a]]['componentType'], J['accessors'][att[a]]['type']
            dt = {5126: '<f4', 5123: '<u2', 5121: 'u1', 5125: '<u4'}[comp]
            att[a] = put(J, BIN, np.ascontiguousarray(arr, dt), typ, comp, a == 'POSITION')
        if 'TEXCOORD_0' not in att:
            att['TEXCOORD_0'] = put(J, BIN, np.ascontiguousarray(newUV, '<f4'), 'VEC2', 5126)
        pr['indices'] = put(J, BIN, np.ascontiguousarray(inv, '<u4'), 'SCALAR', 5125)
        pr['material'] = 0
    # 旧的访问器、bufferView、调色板贴图去掉，重新紧凑地排（同 skinbake.py）
    usedA = sorted({i for m in J['meshes'] for p in m['primitives'] for i in list(p['attributes'].values()) + [p['indices']]})
    amap = {old: k for k, old in enumerate(usedA)}
    J['accessors'] = [J['accessors'][i] for i in usedA]
    for m in J['meshes']:
        for p in m['primitives']:
            p['attributes'] = {k: amap[v] for k, v in p['attributes'].items()}
            p['indices'] = amap[p['indices']]
    usedV = sorted({a['bufferView'] for a in J['accessors']} | {im['bufferView'] for im in J['images']})
    vmap, NB, views = {}, bytearray(), []
    for old in usedV:
        v = dict(J['bufferViews'][old])
        while len(NB) % 4:
            NB.append(0)
        o = v.get('byteOffset', 0)
        NB.extend(BIN[o:o + v['byteLength']])
        v['byteOffset'] = len(NB) - v['byteLength']
        vmap[old] = len(views)
        views.append(v)
    for a in J['accessors']:
        a['bufferView'] = vmap[a['bufferView']]
    for im in J['images']:
        im['bufferView'] = vmap[im['bufferView']]
    J['bufferViews'] = views
    J['buffers'] = [{'byteLength': len(NB)}]
    glbfix.write(path, J, NB)
    log('  写好 %s：顶点 %d → %d（UV 接缝处拆开），%.1f MB' % (path, nv0, nv1, os.path.getsize(path) / 1e6))


# ---------------------------------------------------------------- 效果图

def sample(tex, uv, wrap):
    """双线性取样（tex：H×W×3 线性色）；wrap=True 按平铺（Roblox 的做法），否则钳在图内"""
    h, w = tex.shape[:2]
    x, y = uv[:, 0] * w - 0.5, uv[:, 1] * h - 0.5
    x0, y0 = np.floor(x).astype(np.int64), np.floor(y).astype(np.int64)
    fx, fy = (x - x0)[:, None], (y - y0)[:, None]
    if wrap:
        X0, X1, Y0, Y1 = x0 % w, (x0 + 1) % w, y0 % h, (y0 + 1) % h
    else:
        X0, X1, Y0, Y1 = np.clip(x0, 0, w - 1), np.clip(x0 + 1, 0, w - 1), np.clip(y0, 0, h - 1), np.clip(y0 + 1, 0, h - 1)
    return (tex[Y0, X0] * (1 - fx) * (1 - fy) + tex[Y0, X1] * fx * (1 - fy) + tex[Y1, X0] * (1 - fx) * fy + tex[Y1, X1] * fx * fy)


def mip(tex, level):
    for _ in range(level):
        h, w = tex.shape[:2]
        tex = tex[:h // 2 * 2, :w // 2 * 2].reshape(h // 2, 2, w // 2, 2, 3).mean((1, 3))
    return tex


def render(T, UVf, tex, wrap, view, ppu, W, H, c, sun=(0.45, 0.8, -0.4)):
    """带贴图的效果图：正交、太阳 + 天光、太阳的影子（一张阴影贴图）。tex：线性色"""
    d = np.array(view, float)
    d /= np.linalg.norm(d)
    fid, dep, bar = zbuf(project(T.reshape(-1, 3), d, ppu, W, H, c).reshape(-1, 3, 3), W, H)
    m = fid >= 0
    f = fid[m]
    b = bar[m].astype(np.float64)
    uv = (UVf[f] * b[:, :, None]).sum(1)
    P = (T[f] * b[:, :, None]).sum(1)
    n = np.cross(T[f, 1] - T[f, 0], T[f, 2] - T[f, 0])
    n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
    n *= np.where((n @ d) > 0, -1.0, 1.0)[:, None]   # 双面：朝着相机
    s = np.array(sun, float)
    s /= np.linalg.norm(s)
    Rb = np.linalg.norm(T.reshape(-1, 3) - c, axis=1).max()
    Ws = int(2 * Rb * 24) + 4
    sd = zbuf(project(T.reshape(-1, 3), -s, 24, Ws, Ws, c).reshape(-1, 3, 3), Ws, Ws)[1]
    q = project(P + n * 0.05, -s, 24, Ws, Ws, c)
    lit = q[:, 2] <= sd[np.clip(q[:, 1].astype(np.int64), 0, Ws - 1), np.clip(q[:, 0].astype(np.int64), 0, Ws - 1)] + 0.08
    light = 0.42 + 0.18 * np.clip(n[:, 1], 0, 1) + 0.85 * np.clip(n @ s, 0, 1) * lit
    col = sample(tex, uv, wrap) * light[:, None]
    img = np.zeros((H, W, 3))
    img[:] = srgb2lin(np.array([0.86, 0.88, 0.9]))
    img[m] = col
    return lin2srgb(img) * 255


# ---------------------------------------------------------------- 主流程

def bake(key, src=None, out=None, preview=None, log=print):
    spec = SPEC[key]
    src = src or spec['glb']
    out = out or src
    t0 = time.time()
    M = load(src)
    im = palette_image(M)
    if im is None or any(m.get('name') == spec['name'] for m in M.J['materials']):
        log('  %s 已经烘过（没有调色板贴图），不动' % src)
        return
    oldUV = [pm['UV'] for pm in M.prims]
    palette_colors(M, im)
    classify(M, spec)
    T = np.concatenate([pm['P'][pm['I']] for pm in M.prims])
    cls = np.concatenate([pm['cls'] for pm in M.prims])
    pal = np.concatenate([pm['pal'] for pm in M.prims])
    nf = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0])
    A = 0.5 * np.linalg.norm(nf, axis=1)
    Nf = nf / (2 * A[:, None] + 1e-12)
    P = T.reshape(-1, 3)
    c = (P.min(0) + P.max(0)) / 2
    Rb = np.linalg.norm(P - c, axis=1).max() + 0.5
    log('  %s：%d 块、%d 个三角形；类别面积 %s' % (src, len(M.prims), len(T), '、'.join(
        '%s %.0f%%' % (k, 100 * A[cls == C[k]].sum() / A.sum()) for k in CLS if (cls == C[k]).any())))
    # 2. 看得见吗、露出几成 → 密度档：露出 ≥ 三成的满密度，一成到三成的 0.55，更少的 0.3；只从车底下看得见的再降一档
    dirs = fib_dirs(96)
    up, dn, frac = visibility(T, dirs, 10.0, c, Rb)
    imp = np.where(frac >= 0.3, 0, np.where(frac >= 0.1, 1, 2))
    imp = np.where(up, imp, np.minimum(imp + 1, 2))
    fac = np.array(spec.get('fac', (1.0, 0.55, 0.3)))
    faces = np.nonzero(up | dn)[0]
    hidden = np.nonzero(~(up | dn))[0]
    log('    看得见的面 %.0f%%（面积；只从车底下看得见的 %.0f%%；满密度 %.0f%%），看不见的 %d 个面指到实心色块（%.0f 秒）' % (
        100 * A[up].sum() / A.sum(), 100 * A[dn].sum() / A.sum(), 100 * A[faces][imp[faces] == 0].sum() / A.sum(), len(hidden), time.time() - t0))
    # 3. 分层投影、连岛、装箱
    D = dirs18()
    s0 = 12.0
    dirOf, layOf = assign_layers(T, Nf, faces, D, s0)
    isl, isles = make_islands(T, faces, dirOf, layOf, imp, D, s0, 0.25)
    res, pad = spec['res'], 1
    # 实心色块：漆面按迷彩三色各一块、别的类各一块（20 × 20，中间 16 × 16 是色块），看不见的面的 UV 指到中央
    others = [k for k in CLS if k != 'paint']
    swc = [('camo', 'green'), ('camo', 'sand'), ('camo', 'black')] + [('cls', k) for k in others]
    log('    %d 组（方向 × 层）、%d 个岛，最多 %d 层（%.0f 秒）' % (
        len(np.unique(dirOf[faces] * 1000 + layOf[faces])), len(isles), layOf.max() + 1, time.time() - t0))
    s, faceUV, swpos, used = pack(T, isl, isles, fac, len(swc), res, pad, log)
    swpos = swpos + 2
    log('    密度 %.1f 像素 / 格（一个像素 %.1f 厘米；露得少的 %.1f / %.1f 厘米），岛占了贴图 %.0f%%（%.0f 秒）' % (
        s, 100 / (s * S), 100 / (s * fac[1] * S), 100 / (s * fac[2] * S), 100 * used / res / res, time.time() - t0))
    # 4. 贴图像素 → 世界坐标、法线、类；缝隙阴影、涂装
    fid, bary = raster(faceUV[faces], res, res)
    msk = fid >= 0
    ys, xs = np.nonzero(msk)
    f = faces[fid[ys, xs]]
    b = bary[ys, xs].astype(np.float64)
    Pt = (T[f] * b[:, :, None]).sum(1)
    Nt = Nf[f]
    log('    贴图填了 %.0f%%，%d 个像素要烘（%.0f 秒）' % (100 * msk.mean(), len(f), time.time() - t0))
    ao = ao_bake(Pt, Nt, T, dirs, 20.0, c, Rb, log)
    col, rough, thr = shade(spec, cls[f], pal[f], Pt, Nt, ao)
    log('    缝隙阴影平均 %.2f（%.0f 秒）' % (ao.mean(), time.time() - t0))
    colImg = np.zeros((res, res, 3))
    rImg = np.zeros((res, res))
    colImg[ys, xs] = col
    rImg[ys, xs] = rough
    cs = spec['camo']
    for (x, y), (kind, k) in zip(swpos, swc):
        if kind == 'camo':
            v, r = srgb2lin(np.array(cs[k]) / 255.0) * 0.75, spec['rough']['paint']
        else:
            v = srgb2lin(np.array(spec['base'].get(k, (90, 90, 86))) / 255.0) * (1.0 if k in LAMPS else 0.75)
            r = spec['rough'][k]
        colImg[y:y + 16, x:x + 16] = v
        rImg[y:y + 16, x:x + 16] = r
        msk[y:y + 16, x:x + 16] = True   # （swpos 已经挪到 20 × 20 里中间那块的左上角）
    if len(hidden):   # 看不见的面：迷彩看面中心落在哪个颜色上，别的按类
        sN, bN = camo_fields(T[hidden].mean(1) / S, cs)
        camoI = np.where(bN > thr[1], 2, np.where(sN > thr[0], 1, 0))
        otherI = np.array([3 + others.index(CLS[x]) if CLS[x] != 'paint' else 0 for x in cls[hidden]])
        which = np.where(cls[hidden] == C['paint'], camoI, otherI)
        faceUV[hidden] = (swpos[which] + 8.0)[:, None, :]
    colImg = dilate(colImg, msk, 6)
    rImg = dilate(rImg, msk, 6)
    colS = lin2srgb(colImg) * 255
    mr = np.zeros((res, res, 3))
    mr[..., 0] = 255
    mr[..., 1] = rImg * 255
    mrS = np.asarray(Image.fromarray(np.clip(np.round(mr), 0, 255).astype(np.uint8)).resize((spec['mr'], spec['mr']), Image.BILINEAR), np.float64)
    UVn = faceUV / res
    per, off = [], 0
    for pm in M.prims:
        per.append(UVn[off:off + len(pm['I'])])
        off += len(pm['I'])
    if preview:
        os.makedirs(preview, exist_ok=True)
        Image.fromarray(np.clip(np.round(colS), 0, 255).astype(np.uint8)).save(os.path.join(preview, '%s_skin.png' % key))
        texNew = srgb2lin(np.clip(np.round(colS), 0, 255) / 255.0)
        texOld = srgb2lin(im / 255.0)
        UVold = np.concatenate([u[pm['I']] for u, pm in zip(oldUV, M.prims)])
        for nm, v in (('q34', (-0.72, -0.42, 0.55)), ('side', (-1, -0.12, 0.02)), ('rear34', (0.7, -0.4, -0.6))):
            W, H = 1400, 820
            a = render(T, UVold, mip(texOld, 3), True, v, 40, W, H, c)
            bimg = render(T, UVn, texNew, False, v, 40, W, H, c)
            Image.fromarray(np.concatenate([a, bimg], 0).astype(np.uint8)).save(os.path.join(preview, '%s_%s.png' % (key, nm)))
        log('    效果图写到 %s（上：改之前，按 Roblox 平铺 + 双线性 + 第 3 级多级纹理模拟；下：改之后）（%.0f 秒）' % (preview, time.time() - t0))
    write_glb(M, out, per, colS, mrS, spec['name'], log)
    log('  完成（%.0f 秒）。接着跑 python3 -I tools/models/tint.py，用户重导 %s' % (time.time() - t0, out))


if __name__ == '__main__':
    args = [a for a in sys.argv[1:] if '=' not in a]
    opt = dict(a.split('=', 1) for a in sys.argv[1:] if '=' in a)
    bake(args[0], opt.get('src'), opt.get('out'), opt.get('preview'))
