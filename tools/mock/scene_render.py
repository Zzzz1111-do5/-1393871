# 把 tools/mock/loadshots.lua 写出的 3D 场景（<x>.scene.json：镜头、附近零件的形状 / 大小 / CFrame / 颜色 / 材质）画成截图背后那张 3D 图，
#   界面（hud_render.py）再压在上面——整备的 3D 挂点标签、引线在截图里才指得到飞机上真的挂点。
#   python3 -I tools/mock/scene_render.py <x>.scene.json <输出.png>      SS=2（环境变量）：按 2 倍大画（同 hud_render.py 的 SS=2 BIG=1 一起用）
#   近似（不是游戏的渲染器）：方块、楔块、圆柱、球 / 椭球拼成多边形，从远往近画（画家算法），兰伯特光 + 天光、远处起雾；
#   飞机在地上投一块柔和的影子；天是上暗下亮的灰；四角压暗一点。只为看得出标签指着哪儿、整体的气氛，不追求和游戏一模一样
import json, math, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SUN = np.array([-0.45, 0.82, 0.36])
SUN = SUN / np.linalg.norm(SUN)
FOG = np.array([92.0, 96.0, 96.0])


def rot(c):
    return np.array(c[3:12], dtype=float).reshape(3, 3)


def box_faces(sx, sy, sz):
    x, y, z = sx / 2, sy / 2, sz / 2
    v = np.array([[-x, -y, -z], [x, -y, -z], [x, y, -z], [-x, y, -z], [-x, -y, z], [x, -y, z], [x, y, z], [-x, y, z]])
    quads = [(1, 2, 6, 5), (0, 4, 7, 3), (3, 7, 6, 2), (0, 1, 5, 4), (4, 5, 6, 7), (0, 3, 2, 1)]   # 逆时针（从外面看）：法线朝外
    return [[v[i] for i in q] for q in quads]


def wedge_faces(sx, sy, sz):
    # Roblox 楔块：底面整块、后面（+Z）整块，斜面从前下（−Z, −Y）到后上（+Z, +Y）
    x, y, z = sx / 2, sy / 2, sz / 2
    a, b, c, d = [-x, -y, -z], [x, -y, -z], [x, -y, z], [-x, -y, z]
    e, f = [-x, y, z], [x, y, z]
    return [[np.array(p) for p in q] for q in ([a, b, c, d], [d, c, f, e], [b, a, e, f], [b, f, c], [a, d, e])]


def corner_faces(sx, sy, sz):
    # Roblox 角楔块：底面整块，尖顶在 (+X, +Y, −Z) 那个角的正上方
    x, y, z = sx / 2, sy / 2, sz / 2
    a, b, c, d = [-x, -y, -z], [x, -y, -z], [x, -y, z], [-x, -y, z]
    e = [x, y, -z]
    return [[np.array(p) for p in q] for q in ([a, b, c, d], [b, e, c], [a, e, b], [a, d, e], [d, c, e])]


def cyl_faces(sx, sy, sz, n=18):
    r = min(sy, sz) / 2
    h = sx / 2
    ring = [(math.cos(2 * math.pi * k / n) * r, math.sin(2 * math.pi * k / n) * r) for k in range(n)]
    out = []
    for k in range(n):
        y0, z0 = ring[k]
        y1, z1 = ring[(k + 1) % n]
        out.append([np.array([-h, y0, z0]), np.array([-h, y1, z1]), np.array([h, y1, z1]), np.array([h, y0, z0])])
    out.append([np.array([h, y, z]) for y, z in ring])
    out.append([np.array([-h, y, z]) for y, z in ring[::-1]])
    return out


def ell_faces(rx, ry, rz, rings=8, segs=14):
    out = []
    for i in range(rings):
        t0, t1 = math.pi * i / rings - math.pi / 2, math.pi * (i + 1) / rings - math.pi / 2
        for k in range(segs):
            p0, p1 = 2 * math.pi * k / segs, 2 * math.pi * (k + 1) / segs
            def pt(t, p):
                return np.array([math.cos(t) * math.cos(p) * rx, math.sin(t) * ry, math.cos(t) * math.sin(p) * rz])
            q = [pt(t0, p0), pt(t1, p0), pt(t1, p1), pt(t0, p1)]
            out.append(q)
    return out


def faces_of(p):
    sx, sy, sz = p['z']
    k = p.get('k', 'Block')
    if p.get('mesh') == 'Sphere':
        return ell_faces(sx / 2, sy / 2, sz / 2)
    if k == 'Ball':
        r = min(sx, sy, sz) / 2
        return ell_faces(r, r, r)
    if k == 'Cylinder':
        return cyl_faces(sx, sy, sz)
    if k == 'WedgePart':
        return wedge_faces(sx, sy, sz)
    if k == 'CornerWedgePart':
        return corner_faces(sx, sy, sz)
    return box_faces(sx, sy, sz)


# 写实画法：每种材质一个编号、一种纹理（屏幕空间的噪声 / 条纹，近似 Roblox 2022 材质贴图的颗粒、斑驳、砖缝、瓦楞）
MAT_ID = {}
TEX = {
    'Grass': ('g', 0.05, 0.06, 0.035, 0), 'LeafyGrass': ('f', 0.06, 0.07, 0.03, 0), 'Ground': ('n', 0.045, 0.04, 0.03, 0),
    'Mud': ('n', 0.04, 0.04, 0.03, 0), 'Sand': ('n', 0.035, 0.03, 0.025, 0), 'Rock': ('n', 0.06, 0.06, 0.03, 0), 'Pebble': ('n', 0.08, 0.04, 0.02, 0),
    'Concrete': ('n', 0.03, 0.02, 0.015, 0), 'Plaster': ('n', 0.025, 0.02, 0.015, 0), 'Limestone': ('n', 0.03, 0.025, 0.015, 0),
    'Granite': ('n', 0.05, 0.03, 0.015, 0), 'Marble': ('n', 0.02, 0.02, 0.01, 0), 'Pavement': ('n', 0.03, 0.025, 0.015, 0),
    'Cobblestone': ('n', 0.05, 0.04, 0.015, 0), 'Asphalt': ('n', 0.045, 0.015, 0.02, 0), 'Brick': ('s', 0.04, 0.02, 0.015, 5),
    'Slate': ('s', 0.03, 0.025, 0.015, 4), 'ClayRoofTiles': ('s', 0.04, 0.025, 0.015, 4), 'RoofShingles': ('s', 0.04, 0.025, 0.015, 4),
    'CorrodedMetal': ('s', 0.04, 0.035, 0.03, 3), 'DiamondPlate': ('n', 0.05, 0.015, 0.01, 0), 'Metal': ('n', 0.02, 0.015, 0.015, 0),
    'WoodPlanks': ('s', 0.04, 0.025, 0.015, 3), 'Wood': ('n', 0.05, 0.03, 0.015, 0), 'Fabric': ('n', 0.03, 0.02, 0.01, 0),
    'CeramicTiles': ('s', 0.03, 0.015, 0.01, 4), 'SmoothPlastic': ('n', 0.012, 0.01, 0.01, 0),
    # 地形（大战略的高度网格）：雪、砂岩、玄武岩、盐碱、冰川、水面
    'Snow': ('n', 0.015, 0.02, 0.012, 0), 'Sandstone': ('n', 0.035, 0.035, 0.02, 0), 'Basalt': ('n', 0.05, 0.04, 0.02, 0),
    'Salt': ('n', 0.03, 0.03, 0.02, 0), 'Glacier': ('n', 0.02, 0.025, 0.015, 0), 'Water': ('n', 0.006, 0.008, 0.006, 0),
    'CrackedLava': ('n', 0.05, 0.04, 0.02, 0),
}
for i, k in enumerate(TEX.keys()):
    MAT_ID[k] = i + 2


def texture(img, ids, W, H, k):
    rng = np.random.default_rng(7)

    def layer(div):
        h, w = max(2, H // div), max(2, W // div)
        small = Image.fromarray(((rng.standard_normal((h, w)) * 40) + 128).clip(0, 255).astype('uint8'), 'L')
        return (np.asarray(small.resize((W, H), Image.BICUBIC), float) - 128) / 40

    fine = rng.standard_normal((H, W))
    mid = layer(max(2, 3 * k))
    big = layer(max(4, 18 * k))
    arr = np.asarray(img, float).copy()
    rows = np.arange(H)[:, None]
    for name, (kind, a1, a2, a3, per) in TEX.items():
        m = ids == MAT_ID[name]
        if not m.any():
            continue
        n = a1 * fine + a2 * mid + a3 * big
        if kind == 's' and per:
            stripe = ((rows // max(1, per * k)) % 2) * 2 - 1
            n = n + 0.025 * np.broadcast_to(stripe, (H, W))
        mult = 1 + n
        arr[m] *= mult[m][:, None]
        if kind in ('g', 'f'):   # 草、树叶：大块的黄绿 / 灰绿变化
            arr[m, 0] += (big[m] * 3)
            arr[m, 1] += (big[m] * 2)
    # 调色：压一点饱和、轻 S 曲线（跟游戏里 Look.lua 的 ColorCorrection 一个方向）
    lum = arr @ np.array([0.299, 0.587, 0.114])
    arr = lum[:, :, None] + (arr - lum[:, :, None]) * 0.86
    arr = 128 + (arr - 128) * 1.06
    return Image.fromarray(arr.clip(0, 255).astype('uint8'), 'RGB')


def terrain_tris(sc, cpos, cR, f, W, H, near, real, fogD):
    """地形高度网格（gs_client.lua 导出的 terrain：n × n 个点，每点高度（海里是海底）、材质（调色板编号）、wd（海 = 水深、陆 = −1、沼泽水洼 = −2）、sea = 水面高度）。
    一格两个三角形；点的法线按高度差算，颜色按点算好（光照、雾），交给 raster_terrain 逐像素插值（平滑着色，同游戏里地形材质的过渡）。
    跨水面的三角形按水面那条等高线切成陆、水两块：岸线是平滑的折线（同游戏里体素按占有率画出来的岸）。
    水：按水深从浅滩的绿过渡到水色，加天空的反光（菲涅耳）和太阳的高光。
    返回 (三角形列表 [(屏幕三点, 三点深度, 三点颜色, 三点材质名)], 地面高度查询)"""
    T = sc['terrain']
    n = int(T['n'])
    step = float(T['step'])
    x0, z0 = float(T['x0']), float(T['z0'])
    h = np.array(T['h'], float).reshape(n, n)
    mi = np.rint(np.array(T['m'], float)).astype(int).reshape(n, n) - 1
    wd = np.array(T['w'], float).reshape(n, n)
    sea = float(T['sea']) if T.get('sea') is not None else -1e9
    pal = T['pal']
    names = [q[0] for q in pal]
    pcol = srgb2lin(np.array([[q[1], q[2], q[3]] for q in pal], float))
    puddle = wd <= -1.5
    jj, ii = np.mgrid[0:n, 0:n]
    X, Z = x0 + ii * step, z0 + jj * step
    PL = np.stack([X, h, Z], axis=-1)                      # 地面（海里是海底）
    PW = np.stack([X, np.full_like(h, sea), Z], axis=-1)   # 水面
    depth = np.clip(sea - h, 0, None)
    dhdx = np.gradient(h, step, axis=1)
    dhdz = np.gradient(h, step, axis=0)
    N = np.stack([-dhdx, np.ones_like(h), -dhdz], axis=-1)
    N /= np.linalg.norm(N, axis=-1, keepdims=True)
    fogc = np.array([184.0, 188.0, 190.0]) if real else FOG
    fk = 0.85 if real else 0.8

    def fogged(c, P):
        dist = np.linalg.norm(cpos[None, None, :] - P, axis=-1)
        fg = (1 - np.exp(-dist / (fogD if real else 2600.0)))[..., None]
        return c * (1 - fk * fg) + fogc * fk * fg

    sky_l = srgb2lin([176, 190, 200])
    wi = names.index('Water') if 'Water' in names else -1
    deep = pcol[wi] * 0.92 if wi >= 0 else srgb2lin([36, 64, 72])
    shallow = srgb2lin([78, 112, 108])

    def water_col(P, dep):
        V = cpos[None, None, :] - P
        Vn = V / np.maximum(np.linalg.norm(V, axis=-1), 1e-6)[..., None]
        kd = (np.clip(dep / 2.2, 0, 1) ** 0.7)[..., None]   # 只有贴着岸的一窄条是浅水色（原来五格深以内都浅，海里一团团像云）
        base = shallow * (1 - kd) + deep * kd
        col = base * (0.22 + 0.3 + 0.78 * max(0.0, float(SUN[1])))
        fres = (0.03 + 0.97 * (1 - np.clip(Vn[..., 1], 0, 1)) ** 5)[..., None]
        spec = (np.clip(Vn @ np.array([-SUN[0], SUN[1], -SUN[2]]), 0, None) ** 160 * 1.6)[..., None]
        return col * (1 - fres) + sky_l * fres + spec

    # 陆地的颜色（地面的点；沼泽水洼是一半地面一半浅水）
    base = pcol[mi]
    diff = np.clip(N @ SUN, 0, None)
    sky = 0.5 + 0.5 * N[..., 1]
    landc = base * (0.22 + 0.3 * sky + 0.78 * diff)[..., None]
    pud = 0.5 * landc + 0.5 * water_col(PL, np.full_like(h, 0.3))
    landc = np.where(puddle[..., None], pud, landc)
    cL = fogged(lin2srgb(landc), PL)
    cW = fogged(lin2srgb(water_col(PW, depth)), PW)
    matL = np.array(names, dtype=object)[mi]

    def proj(P):
        PC = (P - cpos) @ cR
        z = -PC[..., 2]
        zs = np.maximum(z, 1e-6)
        return W / 2 + PC[..., 0] / zs * f * (H / 2), H / 2 - PC[..., 1] / zs * f * (H / 2), z

    sxL, syL, zL = proj(PL)
    sxW, syW, zW = proj(PW)
    above = (h - sea) > 0
    J, I = np.mgrid[0:n - 1, 0:n - 1]
    A, B, Cc, D = (J, I), (J, I + 1), (J + 1, I + 1), (J + 1, I)
    out = []

    def whole(mask, v, sx, sy, zz_, cc, water):
        zz = np.stack([zz_[v[0]], zz_[v[1]], zz_[v[2]]], -1)
        xs = np.stack([sx[v[0]], sx[v[1]], sx[v[2]]], -1)
        ys = np.stack([sy[v[0]], sy[v[1]], sy[v[2]]], -1)
        ok = mask & (zz > near).all(-1)
        ok &= ~((xs < 0).all(-1) | (xs > W).all(-1) | (ys < 0).all(-1) | (ys > H).all(-1))
        for a, b in zip(*np.nonzero(ok)):
            vv = [(v[q][0][a, b], v[q][1][a, b]) for q in range(3)]
            out.append(([(xs[a, b, q], ys[a, b, q]) for q in range(3)], [zz[a, b, q] for q in range(3)], [cc[p] for p in vv],
                        ['Water'] * 3 if water else [matL[p] for p in vv]))

    def add_poly(pts, cols, mats):
        if len(pts) < 3:
            return
        pc = (np.array(pts) - cpos) @ cR
        if (-pc[:, 2] <= near).any():
            return
        scr = [(W / 2 + q[0] / -q[2] * f * (H / 2), H / 2 - q[1] / -q[2] * f * (H / 2)) for q in pc]
        zs = [-q[2] for q in pc]
        for k in range(1, len(pts) - 1):   # 扇形切成三角形
            out.append(([scr[0], scr[k], scr[k + 1]], [zs[0], zs[k], zs[k + 1]], [cols[0], cols[k], cols[k + 1]], [mats[0], mats[k], mats[k + 1]]))

    for v in ((A, B, Cc), (A, Cc, D)):
        nab = above[v[0]].astype(int) + above[v[1]] + above[v[2]]
        whole(nab == 3, v, sxL, syL, zL, cL, False)
        whole(nab == 0, v, sxW, syW, zW, cW, True)
        # 跨水面的：沿等高线切开（切点：陆的那块用陆上那个点的颜色，水的那块用水里那个点的颜色）
        for a, b in zip(*np.nonzero((nab > 0) & (nab < 3))):
            vs = [(v[q][0][a, b], v[q][1][a, b]) for q in range(3)]
            lp, lc, lm, wp, wc = [], [], [], [], []
            for q in range(3):
                ja, ia = vs[q]
                jb, ib = vs[(q + 1) % 3]
                da, db = h[ja, ia] - sea, h[jb, ib] - sea
                if da > 0:
                    lp.append(PL[ja, ia])
                    lc.append(cL[ja, ia])
                    lm.append(matL[ja, ia])
                else:
                    wp.append(PW[ja, ia])
                    wc.append(cW[ja, ia])
                if (da > 0) != (db > 0):
                    t = da / (da - db)
                    pt = PL[ja, ia] + (PL[jb, ib] - PL[ja, ia]) * t
                    pt[1] = sea
                    land_end = (ja, ia) if da > 0 else (jb, ib)
                    water_end = (jb, ib) if da > 0 else (ja, ia)
                    lp.append(pt)
                    lc.append(cL[land_end])
                    lm.append(matL[land_end])
                    wp.append(pt)
                    wc.append(cW[water_end])
            add_poly(lp, lc, lm)
            add_poly(wp, wc, ['Water'] * len(wp))

    def h_at(x, zz):
        fi, fj = (x - x0) / step, (zz - z0) / step
        i0 = int(min(max(math.floor(fi), 0), n - 2))
        j0 = int(min(max(math.floor(fj), 0), n - 2))
        tx = min(max(fi - i0, 0.0), 1.0)
        tz = min(max(fj - j0, 0.0), 1.0)
        ab = h[j0, i0] + (h[j0, i0 + 1] - h[j0, i0]) * tx
        cd = h[j0 + 1, i0] + (h[j0 + 1, i0 + 1] - h[j0 + 1, i0]) * tx
        return max(float(ab + (cd - ab) * tz), sea)
    return out, h_at


# 地形上用的材质：条纹类的（砖、木板、板岩）按屏幕横条画在地上像扫描线，换成同色调的噪声
TERR_ALIAS = {'Brick': 'Ground', 'WoodPlanks': 'Wood', 'Slate': 'Rock', 'ClayRoofTiles': 'Ground', 'RoofShingles': 'Rock', 'CeramicTiles': 'Concrete',
              'CorrodedMetal': 'Rock'}


def raster_terrain(tris, W, H):
    """三角形逐像素插值（重心坐标）+ 深度缓冲：颜色平滑过渡；材质按离得最近的那个点（纹理噪声用）。
    返回 (颜色 H × W × 3, 盖到的像素, 材质编号 H × W)"""
    img = np.zeros((H, W, 3), np.float32)
    zb = np.full((H, W), np.inf, np.float32)
    mat = np.zeros((H, W), np.uint8)
    for pts, zs, cols, mats in tris:
        (ax, ay), (bx, by), (cx, cy) = pts
        x0 = max(int(math.floor(min(ax, bx, cx))), 0)
        x1 = min(int(math.ceil(max(ax, bx, cx))), W - 1)
        y0 = max(int(math.floor(min(ay, by, cy))), 0)
        y1 = min(int(math.ceil(max(ay, by, cy))), H - 1)
        if x0 > x1 or y0 > y1:
            continue
        d = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(d) < 1e-9:
            continue
        px = np.arange(x0, x1 + 1, dtype=np.float32)[None, :] + 0.5
        py = np.arange(y0, y1 + 1, dtype=np.float32)[:, None] + 0.5
        w0 = ((by - cy) * (px - cx) + (cx - bx) * (py - cy)) / d
        w1 = ((cy - ay) * (px - cx) + (ax - cx) * (py - cy)) / d
        w2 = 1 - w0 - w1
        inside = (w0 >= -1e-4) & (w1 >= -1e-4) & (w2 >= -1e-4)
        if not inside.any():
            continue
        zz = w0 * zs[0] + w1 * zs[1] + w2 * zs[2]
        sub = zb[y0:y1 + 1, x0:x1 + 1]
        m = inside & (zz < sub)
        if not m.any():
            continue
        sub[m] = zz[m]
        c0, c1, c2 = cols
        col = w0[..., None] * c0 + w1[..., None] * c1 + w2[..., None] * c2
        img[y0:y1 + 1, x0:x1 + 1][m] = col[m]
        ids = [MAT_ID.get(TERR_ALIAS.get(q, q), 1) for q in mats]
        if ids[0] == ids[1] == ids[2]:
            mat[y0:y1 + 1, x0:x1 + 1][m] = ids[0]
        else:
            near_id = np.where((w0 >= w1) & (w0 >= w2), ids[0], np.where(w1 >= w2, ids[1], ids[2]))
            mat[y0:y1 + 1, x0:x1 + 1][m] = near_id[m]
    return img, np.isfinite(zb), mat


def srgb2lin(c):
    return (np.asarray(c, float) / 255.0) ** 2.2


def lin2srgb(c):
    return np.clip(np.asarray(c, float), 0, 1) ** (1 / 2.2) * 255.0


def render_vp(sc, out):
    """视口里的小场景（整备资料卡里那枚弹：loadshots.lua 写的 <名>.vp.json）：透明底、照视口自己的灯（LightDirection、Ambient、LightColor），
    不投影子、不起雾、不压暗四角；hud_render.py 用 vp:<视口名>=图 贴到视口那一块"""
    ss = int(os.environ.get('SS', '1'))
    AA = 3
    W0, H0 = int(round(sc.get('vw', 276))), int(round(sc.get('vh', 72)))
    W, H = max(2, W0 * ss * AA), max(2, H0 * ss * AA)
    cam = sc['cam']
    cpos = np.array(cam[0:3], float)
    cR = rot(cam)
    f = 1.0 / math.tan(math.radians(sc.get('fov', 20)) / 2)
    L = -np.array(sc.get('light', [-1, -1, -0.5]), float)
    L = L / max(1e-9, np.linalg.norm(L))
    amb = np.array(sc.get('amb', [90, 90, 90]), float) / 255.0
    lc = np.array(sc.get('lightC', [255, 250, 240]), float) / 255.0
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img, 'RGBA')
    polys = []
    for p in sc['parts']:
        tr = float(p.get('t', 0))
        if tr >= 0.97:
            continue
        pos = np.array(p['f'][0:3], float)
        R = rot(p['f'])
        base = srgb2lin(p['c'])
        for face in faces_of(p):
            wv = [pos + R @ v for v in face]
            nrm = np.cross(wv[1] - wv[0], wv[2] - wv[0])
            ln = np.linalg.norm(nrm)
            if ln < 1e-9 and len(wv) > 3:
                nrm = np.cross(wv[2] - wv[0], wv[3] - wv[0])
                ln = np.linalg.norm(nrm)
            if ln < 1e-9:
                continue
            nrm = nrm / ln
            cen = sum(wv) / len(wv)
            if np.dot(nrm, cpos - cen) <= 0 and tr < 0.05:
                continue
            pc = [(v - cpos) @ cR for v in wv]
            if any(-q[2] < 0.05 for q in pc):
                continue
            pts = [(W / 2 + q[0] / -q[2] * f * (H / 2), H / 2 - q[1] / -q[2] * f * (H / 2)) for q in pc]
            depth = float(np.mean([-q[2] for q in pc]))
            diff = max(0.0, float(np.dot(nrm, L)))
            spec = max(0.0, float(np.dot(nrm, (L + (cpos - cen) / max(1e-9, np.linalg.norm(cpos - cen))) / 2))) ** 24 * (0.5 if p.get('m') in ('Metal', 'SmoothPlastic', 'Glass') else 0.15)
            col = base * (amb * 0.9 + lc * diff * 0.95) + spec
            c = lin2srgb(col)
            a = int(255 * (1 - tr) * (0.7 if p.get('m') == 'Glass' else 1))
            polys.append((depth, pts, (int(c[0]), int(c[1]), int(c[2]), a)))
    polys.sort(key=lambda r: -r[0])
    for _, pts, col in polys:
        draw.polygon(pts, fill=col, outline=col)
    img = img.resize((W // AA, H // AA), Image.LANCZOS)
    img.save(out)
    print('写到', out, '视口零件', len(sc['parts']), '面', len(polys))


def main():
    sc = json.load(open(sys.argv[1], encoding='utf-8'))
    out = sys.argv[2]
    if sc.get('vp'):
        render_vp(sc, out)
        return
    ss = int(os.environ.get('SS', '1'))
    AA = 2
    W0, H0 = int(sc.get('vw', 1280)), int(sc.get('vh', 720))
    W, H = W0 * ss * AA, H0 * ss * AA
    cam = sc['cam']
    cpos = np.array(cam[0:3], float)
    cR = rot(cam)
    f = 1.0 / math.tan(math.radians(sc.get('fov', 40)) / 2)
    near = 0.4
    gy = float(sc.get('gy', 0))

    def to_cam(pw):
        return (pw - cpos) @ cR   # = R^T (p - pos)

    def project(pc):
        z = -pc[2]
        return (W / 2 + pc[0] / z * f * (H / 2), H / 2 - pc[1] / z * f * (H / 2))

    def clip(poly):
        out_p = []
        n = len(poly)
        for i in range(n):
            a, b = poly[i], poly[(i + 1) % n]
            ina, inb = a[2] <= -near, b[2] <= -near
            if ina:
                out_p.append(a)
            if ina != inb:
                t = (-near - a[2]) / (b[2] - a[2])
                out_p.append(a + (b - a) * t)
        return out_p

    # 「写实」画法（场景里 real = true，建国的测试用）：白天有雾的天、按材质加纹理、跟游戏一样压饱和——不然平涂的颜色看着像卡通
    real = bool(sc.get('real'))
    # 天：上暗下亮
    img = Image.new('RGB', (W, H))
    top, hor = np.array([40.0, 44.0, 46.0]), np.array([104.0, 106.0, 102.0])
    if real:
        top, hor = np.array([118.0, 134.0, 150.0]), np.array([192.0, 196.0, 198.0])
    ys = np.linspace(0, 1, H)[:, None]
    grad = top[None, :] * (1 - ys) + hor[None, :] * ys
    img = Image.fromarray(np.repeat(grad[:, None, :], W, axis=1).astype('uint8'), 'RGB')
    draw = ImageDraw.Draw(img, 'RGBA')

    polys_bg, polys_plane = [], []
    shadow = Image.new('L', (W, H), 0)
    sd = ImageDraw.Draw(shadow)
    h_at = None
    terr = None
    if sc.get('terrain'):
        tris, h_at = terrain_tris(sc, cpos, cR, f, W, H, near, real, float(sc.get('fogD', 1500)))
        terr = raster_terrain(tris, W, H)
        timg, tcov, _ = terr
        arr0 = np.asarray(img, np.float32).copy()
        sea_y = sc['terrain'].get('sea')
        if sea_y is not None:
            # 地形网格外面：整片海面（每个像素的视线和海面求交：深水色 + 天光反射 + 远处的雾），不再露出天空的渐变（看着像云雾）
            yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
            dx = (xx + 0.5 - W / 2) / (f * (H / 2))
            dy = -(yy + 0.5 - H / 2) / (f * (H / 2))
            dirs = np.stack([dx, dy, -np.ones_like(dx)], -1) @ cR.T
            dirs /= np.linalg.norm(dirs, axis=-1, keepdims=True)
            tpl = (float(sea_y) - cpos[1]) / np.minimum(dirs[..., 1], -1e-4)
            hit = tpl > 0
            dist = np.where(hit, tpl, 1e9)
            deep = srgb2lin(np.array([36, 64, 72], float)) * 0.92
            vy = np.clip(-dirs[..., 1], 0, 1)
            fres = (0.03 + 0.97 * (1 - vy) ** 5)[..., None]
            refl = dirs * np.array([1.0, -1.0, 1.0])   # 视线照水面反射
            spec = (np.clip(refl @ SUN, 0, None) ** 160 * 1.2)[..., None]
            col = deep * (0.52 + 0.78 * max(0.0, float(SUN[1]))) * (1 - fres) + srgb2lin(np.array([176, 190, 200], float)) * fres + spec
            c = lin2srgb(col)
            fg = (1 - np.exp(-dist / float(sc.get('fogD', 1500))))[..., None]
            c = c * (1 - 0.85 * fg) + np.array([184.0, 188.0, 190.0]) * 0.85 * fg
            m_ocean = hit & ~tcov
            arr0[m_ocean] = c[m_ocean]
        arr0[tcov] = timg[tcov]
        img = Image.fromarray(arr0.clip(0, 255).astype('uint8'), 'RGB')
        draw = ImageDraw.Draw(img, 'RGBA')
    for p in sc['parts']:
        tr = float(p.get('t', 0))
        if tr >= 0.97:
            continue
        pos = np.array(p['f'][0:3], float)
        R = rot(p['f'])
        base = srgb2lin(p['c'])
        mat = p.get('m', '')
        plane = bool(p.get('pl'))
        for face in faces_of(p):
            wv = [pos + R @ v for v in face]
            if len(wv) < 3:
                continue
            nrm = np.cross(wv[1] - wv[0], wv[2] - wv[0])
            ln = np.linalg.norm(nrm)
            if ln < 1e-9:
                if len(wv) > 3:
                    nrm = np.cross(wv[2] - wv[0], wv[3] - wv[0])
                    ln = np.linalg.norm(nrm)
                if ln < 1e-9:
                    continue
            nrm = nrm / ln
            cen = sum(wv) / len(wv)
            view = cpos - cen
            if np.dot(nrm, view) <= 0 and tr < 0.05:
                continue   # 背面
            pc = [to_cam(v) for v in wv]
            cp = clip(pc)
            if len(cp) < 3:
                continue
            pts = [project(v) for v in cp]
            depth = float(np.mean([-v[2] for v in cp]))
            dist = float(np.linalg.norm(view))
            if mat == 'Neon':
                col = base * 1.15
            else:
                diff = max(0.0, float(np.dot(nrm, SUN)))
                sky = 0.5 + 0.5 * float(nrm[1])
                k = 0.22 + 0.3 * sky + 0.78 * diff
                if mat in ('Metal', 'DiamondPlate', 'Foil'):
                    k *= 0.92
                col = base * k
            c = lin2srgb(col)
            if real:
                fog = 1 - math.exp(-dist / float(sc.get('fogD', 1500)))
                c = c * (1 - 0.85 * fog) + np.array([184.0, 188.0, 190.0]) * 0.85 * fog
            else:
                fog = 1 - math.exp(-dist / 2600.0)
                c = c * (1 - 0.8 * fog) + FOG * 0.8 * fog
            a = int(255 * (1 - tr) * (0.55 if mat == 'Glass' else 1))
            rec = (depth, pts, (int(c[0]), int(c[1]), int(c[2]), a), mat)
            (polys_plane if plane else polys_bg).append(rec)
            if plane and tr < 0.5:   # 影子：沿太阳的方向压到地面上
                sh = []
                for v in wv:
                    g0 = h_at(v[0], v[2]) if h_at else gy
                    t = (v[1] - g0) / max(SUN[1], 0.2)
                    g = v - SUN * t
                    g[1] = (h_at(g[0], g[2]) + 0.05) if h_at else gy
                    gc = to_cam(g)
                    if gc[2] > -near:
                        sh = None
                        break
                    sh.append(project(gc))
                if sh and len(sh) >= 3:
                    sd.polygon(sh, fill=255)
    # 材质编号图（跟颜色同一个先后次序画）：写实画法按它加纹理
    mid = Image.new('L', (W, H), 0) if real else None
    if real and terr is not None:
        mid = Image.fromarray(terr[2], 'L')
    mdraw = ImageDraw.Draw(mid) if real else None
    polys_bg.sort(key=lambda r: -r[0])
    for _, pts, col, mat in polys_bg:
        draw.polygon(pts, fill=col)
        if real and col[3] > 230:
            mdraw.polygon(pts, fill=MAT_ID.get(mat, 1))
    sm = shadow.filter(ImageFilter.GaussianBlur(5 * ss * AA))
    dark = Image.new('RGB', (W, H), (10, 12, 12))
    img = Image.composite(dark, img, sm.point(lambda v: int(v * 0.55)))
    draw = ImageDraw.Draw(img, 'RGBA')
    polys_plane.sort(key=lambda r: -r[0])
    for _, pts, col, mat in polys_plane:
        draw.polygon(pts, fill=col, outline=col)
        if real and col[3] > 230:
            mdraw.polygon(pts, fill=MAT_ID.get(mat, 1))
    if real:
        img = texture(img, np.asarray(mid), W, H, ss * AA)
    # 四角压暗一点
    yy, xx = np.mgrid[0:H, 0:W]
    r = np.sqrt(((xx - W / 2) / (W / 2)) ** 2 + ((yy - H / 2) / (H / 2)) ** 2)
    vig = np.clip((r - 0.65) / 0.75, 0, 1) * 0.42
    arr = np.asarray(img, float) * (1 - vig[:, :, None])
    img = Image.fromarray(arr.clip(0, 255).astype('uint8'), 'RGB')
    img = img.resize((W // AA, H // AA), Image.LANCZOS)
    img.save(out)
    print('写到', out, '零件', len(sc['parts']), '面', len(polys_bg) + len(polys_plane))


main()
