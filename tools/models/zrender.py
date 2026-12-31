# 带深度缓冲的正交渲染（核对模型用：erasplit.py 的预览；比 glbview.py 的画家算法准——大三角形盖在小块上面的时候不会画错前后）
#   raster(T, C, view, px, box=None, edges=True, ids=None) → (图 H×W×3 float, 每个像素的三角形所属编号 H×W, 投影信息)
#     T 三角形 k×3×3（车的坐标：格，X 右、Y 上、−Z 朝前），C 每个三角形的颜色 k×3（0–255），ids 每个三角形的编号（可选）
#     view：top 从上往下、bottom 从下往上、side 从右边（+X）看、side2 从左边看、front 从车头前面看、back 从车尾看
#     UV（k×3×2）、TEXI（每个三角形用哪张贴图，-1 没有）、texs（贴图表，H×W×3 float 0–255）：给了就按像素取贴图
#   proj(q, info, px) → 像素坐标；ticks(draw, info, px) 画 1 格一条的刻度
#   textured(J, BIN, ms) → 整车的 T、C、UV、TEXI、texs（照材质的底色贴图）
import numpy as np

VIEWS = {'top': (0, 2, 1, 1, False, False), 'bottom': (0, 2, 1, -1, False, True), 'side': (2, 1, 0, 1, True, False), 'side2': (2, 1, 0, -1, True, True),
         'front': (0, 1, 2, -1, True, False), 'back': (0, 1, 2, 1, True, True)}


def raster(T, C, view, px, box=None, edges=True, ids=None, bg=(16, 17, 19), UV=None, TEXI=None, texs=None):
    ux, uy, dz, sgn, flipy, flipx = VIEWS[view]
    P = T.reshape(-1, 3)
    mn, mx = (np.array(box[:3], float), np.array(box[3:], float)) if box is not None else (P.min(axis=0), P.max(axis=0))
    W = int((mx[ux] - mn[ux]) * px) + 1
    H = int((mx[uy] - mn[uy]) * px) + 1
    zb = np.full((H, W), -1e9)
    img = np.zeros((H, W, 3), np.float32) + np.array(bg, np.float32)
    idb = np.full((H, W), -1, np.int64)
    X = (T[:, :, ux] - mn[ux]) * px
    if flipx:
        X = (W - 1) - X
    Y = (mx[uy] - T[:, :, uy]) * px if flipy else (T[:, :, uy] - mn[uy]) * px
    Z = T[:, :, dz] * sgn            # 越大离眼睛越近
    nrm = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0])
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-9)
    light = np.abs(nrm[:, dz]) * 0.55 + 0.45
    x0 = np.floor(X.min(axis=1)).astype(int)
    x1 = np.ceil(X.max(axis=1)).astype(int)
    y0 = np.floor(Y.min(axis=1)).astype(int)
    y1 = np.ceil(Y.max(axis=1)).astype(int)
    zlo, zhi = (mn[dz], mx[dz]) if box is not None else (-1e9, 1e9)
    for i in range(len(T)):
        a0, a1, b0, b1 = max(x0[i], 0), min(x1[i], W - 1), max(y0[i], 0), min(y1[i], H - 1)
        if a0 > a1 or b0 > b1:
            continue
        gx, gy = np.meshgrid(np.arange(a0, a1 + 1) + 0.5, np.arange(b0, b1 + 1) + 0.5)
        ax, ay, bx, by, cx, cy = X[i, 0], Y[i, 0], X[i, 1], Y[i, 1], X[i, 2], Y[i, 2]
        den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(den) < 1e-9:
            continue
        w0 = ((by - cy) * (gx - cx) + (cx - bx) * (gy - cy)) / den
        w1 = ((cy - ay) * (gx - cx) + (ax - cx) * (gy - cy)) / den
        w2 = 1 - w0 - w1
        inside = (w0 >= -1e-4) & (w1 >= -1e-4) & (w2 >= -1e-4)
        if not inside.any():
            continue
        z = w0 * Z[i, 0] + w1 * Z[i, 1] + w2 * Z[i, 2]
        zr = z * sgn                  # 深度轴上的真实坐标：盒子外面的不画（剖开看）
        sub = zb[b0:b1 + 1, a0:a1 + 1]
        upd = inside & (z > sub) & (zr >= zlo - 1e-6) & (zr <= zhi + 1e-6)
        if not upd.any():
            continue
        sub[upd] = z[upd]
        col = C[i] * light[i]
        simg = img[b0:b1 + 1, a0:a1 + 1]
        if UV is not None and TEXI is not None and TEXI[i] >= 0:
            # 按像素取贴图（UV 插值）：C 当底色倍数（0–255 → 0–1）
            tx = texs[TEXI[i]]
            th, tw = tx.shape[:2]
            uu = w0[upd] * UV[i, 0, 0] + w1[upd] * UV[i, 1, 0] + w2[upd] * UV[i, 2, 0]
            vv = w0[upd] * UV[i, 0, 1] + w1[upd] * UV[i, 1, 1] + w2[upd] * UV[i, 2, 1]
            xi = np.clip((np.mod(uu, 1.0) * tw).astype(int), 0, tw - 1)
            yi = np.clip((np.mod(vv, 1.0) * th).astype(int), 0, th - 1)
            simg[upd] = tx[yi, xi] * (C[i] / 255.0) * light[i]
        else:
            simg[upd] = col
        if edges:
            e = np.minimum(np.minimum(w0, w1), w2)
            simg[upd & (e < 0.03)] = simg[upd & (e < 0.03)] * 0.5
        if ids is not None:
            idb[b0:b1 + 1, a0:a1 + 1][upd] = ids[i]
    return img, idb, (mn, mx, W, H, ux, uy, flipx, flipy)


def proj(q, info, px):
    mn, mx, W, H, ux, uy, flipx, flipy = info
    x = (q[ux] - mn[ux]) * px
    if flipx:
        x = (W - 1) - x
    y = (mx[uy] - q[uy]) * px if flipy else (q[uy] - mn[uy]) * px
    return x, y


def ticks(d, info, px, col=(255, 255, 255)):
    mn, mx, W, H, ux, uy, flipx, flipy = info
    for a in np.arange(np.ceil(mn[ux]), mx[ux] + 1e-6, 1.0):
        q = mn.copy()
        q[ux] = a
        x = proj(q, info, px)[0]
        d.line([(x, H - 8), (x, H)], fill=col)
        d.text((x + 2, H - 20), '%g' % a, fill=col)
    for a in np.arange(np.ceil(mn[uy]), mx[uy] + 1e-6, 1.0):
        q = mn.copy()
        q[uy] = a
        y = proj(q, info, px)[1]
        d.line([(0, y), (8, y)], fill=col)
        d.text((10, y - 5), '%g' % a, fill=col)


def textured(J, BIN, ms, keep=None):
    """整车带贴图渲染要的数组：keep(mesh) 为假的块不要"""
    import io
    from PIL import Image
    texs, tmap = [], {}

    def tex_of(mat):
        if mat is None:
            return -1, (255.0, 255.0, 255.0)
        m = J['materials'][mat]
        pbr = m.get('pbrMetallicRoughness', {})
        f = pbr.get('baseColorFactor', [1, 1, 1, 1])
        t = pbr.get('baseColorTexture')
        sg = m.get('extensions', {}).get('KHR_materials_pbrSpecularGlossiness')
        if t is None and sg:
            t = sg.get('diffuseTexture')
            f = sg.get('diffuseFactor', f)
        col = tuple(255.0 * (c ** (1 / 2.2)) for c in f[:3])
        if t is None:
            return -1, col
        src = J['textures'][t['index']].get('source')
        if src not in tmap:
            im = J['images'][src]
            bv = J['bufferViews'][im['bufferView']]
            o = bv.get('byteOffset', 0)
            try:
                a = np.asarray(Image.open(io.BytesIO(BIN[o:o + bv['byteLength']])).convert('RGB'), dtype=np.float32)
                tmap[src] = len(texs)
                texs.append(a)
            except Exception:
                tmap[src] = -1
        return tmap[src], col
    Ts, Cs, UVs, TIs = [], [], [], []
    for m in ms:
        if len(m.idx) == 0 or (keep is not None and not keep(m)):
            continue
        ti, col = tex_of(m.mat)
        k = len(m.idx)
        Ts.append(m.P[m.idx])
        Cs.append(np.tile(np.array(col), (k, 1)))
        UVs.append(m.UV[m.idx] if m.UV is not None else np.zeros((k, 3, 2)))
        TIs.append(np.full(k, ti if m.UV is not None else -1))
    return np.concatenate(Ts), np.concatenate(Cs), np.concatenate(UVs), np.concatenate(TIs), texs
