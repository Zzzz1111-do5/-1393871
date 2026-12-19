# 飞机俯视图（用户 12-06「飞机小图标太假」）：原来开飞机时左下的损伤图是十几个圆角方块拼的「十字」（机身一根棍、机翼两块板），
#   直升机是几根棍；小地图、击杀栏、科技树上的飞机兵种图标也是几根转过角度的细条拼的——一看就是假的。
#   这里直接拿每架飞机的原模型（models/air/<文件>.glb）从正上方投影，按零件分层，画成真飞机的俯视剪影：
#   · 损伤图（WtAir.lua）每层一张白色蒙版，游戏里按那一块的血染色（淡灰好、黄伤、橙重伤、红没了）：
#       固定翼：fuse 机身、wingL / wingR 左右机翼（翼根到翼尖）、tail 尾翼（平尾、垂尾；鸭翼也算，同是俯仰 / 偏航操纵面）、
#               ctrl* 舵面（副翼、襟翼、升降舵、方向舵……按模型里切出来的活动块）、engL / engR / engC 发动机（按尾喷口往前一段，
#               打在机身 / 发动机舱里）、fuel 机身油箱、pilot 座舱盖
#       直升机：fuse 座舱 + 机身（含短翼）、tail 尾梁 + 尾桨、eng 发动机（旋翼轴两边）、fuel、pilot；旋翼不出图——
#               游戏里按 rotors 的数（桨毂位置、半径、几片桨叶、桨叶宽、角度）用细条画（省图集）
#     机身 / 机翼怎么分：机翼薄、机身厚——每个像素量机体在这一点上下表面的高差（俯视的厚度图），厚的且和中线连着的是机身；
#     尾翼：舵面元数据里的平尾 / 升降舵 / 方向舵往前一点算起，机身以外的块按连着谁分给机翼或尾翼。各块之间留一道细缝（看得出分块）
#   · 兵种图标（WtIcons.lua：小地图、击杀栏、科技树、头顶标记）：战斗机 = 苏-35、攻击机 = A-10、轰炸机 = 轰-6K 的俯视剪影，
#     直升机 = UH-60 机身 + 四片桨叶摆成「X」；都是俯视（小地图上跟着航向转）；16 / 32 像素两套，细天线、空速管去掉
#   · 自己那架（TankHud.lua 圆形小地图正中）：每个模型的整机俯视剪影 32 像素（直升机加一圈桨盘）
#   出：src/ReplicatedStorage/AirTop.lua（位置表 + 每张图的 4 位不透明度游程码，没导入图集时 HudArt.lua 现解成 EditableImage）、
#       models/ui/airtop.glb（图集，N_uiairtop<张>__Body + 记号块 N_uiairtopsig<sig>__Body；Studio「导入 3D」时贴图上传成普通图片）
#   用法（仓库根目录）：python3 -I tools/models/airtop.py [预览目录]
#   要 lune（读 ImportedAir.lua / AirDefs.lua：tools/models/luajson.luau）、numpy、scipy、PIL
import base64, hashlib, io, json, math, os, re, struct, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, HERE)
import glbio   # noqa: E402

PREV = sys.argv[1] if len(sys.argv) > 1 else None
OUT_LUA = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'AirTop.lua')
OUT_GLB = os.path.join(ROOT, 'models', 'ui', 'airtop.glb')
D = 160          # 损伤图：机长、翼展（直升机算上桨盘）里大的那个画多少像素（界面 UIScale 到 1.25 时还是一比一，不糊）
SS = 4           # 超采样（蒙版先画 4 倍大，再按 4 × 4 块平均成抗锯齿的边）
GAP = 3          # 各块之间的缝（超采样像素，约 0.75 个像素）
SELF = 32        # 自己那架（圆形小地图正中）
CLS = (16, 32)   # 兵种图标两套
SHEET = 1024
PAD = 2
CLS_SRC = {'fighter': 'su35', 'attacker': 'a10_v4', 'bomber': 'h6k_v4', 'heli': 'uh60'}


def lua_json(path):
    r = subprocess.run(['lune', 'run', os.path.join('tools', 'models', 'luajson.luau'), path], cwd=ROOT, capture_output=True, text=True)
    line = [ln for ln in r.stdout.strip().split('\n') if ln.startswith('{')]
    if not line:
        raise SystemExit('读不出 %s：%s' % (path, r.stderr[-500:]))
    return json.loads(line[-1])


IA = lua_json('src/ReplicatedStorage/ImportedAir.lua')
AD = lua_json('src/ReplicatedStorage/AirDefs.lua')['D']

TAIL_K = {'stab', 'elev', 'rud', 'fin', 'rv', 'can'}
WING_K = {'ail', 'flap', 'flaperon', 'elevon', 'slat'}


def group_of(meta, part):
    """块名 → 哪一组：body / wl / wr / canopy / rotor / trotor / skip（起落架、座舱里面、尾喷口调节片、减速板）/ ctrl:<组名>"""
    g = (meta.get('parts', {}).get(part) or {}).get('g', 'Body')
    surf = meta.get('surf') or {}
    if g.startswith('Gear') or g.startswith('GDoor') or g.startswith('Pet') or g in ('Pit', 'PitHud', 'Gun', 'GunY', 'Prop', 'PropHub', 'NozL', 'NozR'):
        return 'skip'
    if g in ('Rotor', 'Rotor2'):
        return 'rotor'
    if g == 'TRotor':
        return 'trotor'
    if g == 'Canopy':
        return 'canopy'
    s = surf.get(g)
    if s:
        k = s.get('k')
        if k == 'canopy':
            return 'canopy'
        if k in ('bay', 'bayS', 'kf'):   # 弹舱门、按关键帧动的块（F-22 侧弹舱门……）：机身
            return 'body'
        if k in ('gear', 'gdoor', 'noz', 'pet'):
            return 'skip'
        return 'ctrl:' + g
    if g.startswith('Brk') or g == 'Brake':
        return 'body'
    if g in ('TipL', 'TipR'):   # 折叠的尖：歼-15T 的是平尾尖（舰载机平尾也折），在后半截的算机身（后面按尾翼分）
        c = (meta.get('parts', {}).get(part) or {}).get('c') or [0, 0, 0]
        if c[2] > 0.25 * meta.get('len', 40):
            return 'body'
    if part.endswith('_wL') or g in ('TipL', 'FoldL'):
        return 'wl'
    if part.endswith('_wR') or g in ('TipR', 'FoldR'):
        return 'wr'
    return 'body'


class Raster:
    """俯视：图的 x = 模型 X（左翼在左），y = 模型 Z（−Z 机头朝上）；S 每格几像素（超采样）"""

    def __init__(self, x0, z0, S, W, H):
        self.x0, self.z0, self.S, self.W, self.H = x0, z0, S, W, H

    def uv(self, P):
        return np.stack([(P[:, 0] - self.x0) * self.S, (P[:, 2] - self.z0) * self.S], 1)

    def cover(self, ms):
        im = Image.new('L', (self.W, self.H), 0)
        dr = ImageDraw.Draw(im)
        for m in ms:
            q = self.uv(m.P)
            for t in m.idx:
                dr.polygon([tuple(q[t[0]]), tuple(q[t[1]]), tuple(q[t[2]])], fill=255)
        return np.asarray(im) > 127

    def thick(self, ms):
        """每个像素上下表面的高差（格）：三角形按平均高从低到高画一遍（最后留下的是最上面的），从高到低再画一遍（最下面的）"""
        tris = []
        for m in ms:
            q = self.uv(m.P)
            ym = m.P[:, 1][m.idx].mean(1)
            for t, y in zip(m.idx, ym):
                tris.append((y, (tuple(q[t[0]]), tuple(q[t[1]]), tuple(q[t[2]]))))
        tris.sort(key=lambda a: a[0])
        top = Image.new('I', (self.W, self.H), -10 ** 7)
        bot = Image.new('I', (self.W, self.H), 10 ** 7)
        dt, db = ImageDraw.Draw(top), ImageDraw.Draw(bot)
        for y, tri in tris:
            dt.polygon(list(tri), fill=int(y * 1000))
        for y, tri in reversed(tris):
            db.polygon(list(tri), fill=int(y * 1000))
        a, b = np.asarray(top).astype(np.float64), np.asarray(bot).astype(np.float64)
        th = np.where((a > -10 ** 6) & (b < 10 ** 6), (a - b) / 1000.0, 0.0)
        return np.maximum(th, 0)


def disk(r):
    r = max(1, int(round(r)))
    y, x = np.ogrid[-r:r + 1, -r:r + 1]
    return x * x + y * y <= r * r


def capsule(H, W, cx, z0, z1, hw):
    """竖着的胶囊（发动机、油箱）：中线 x = cx，从 z0 到 z1（像素），半宽 hw"""
    yy, xx = np.mgrid[0:H, 0:W]
    zc = np.clip(yy, min(z0, z1) + hw, max(z0, z1) - hw) if abs(z1 - z0) > 2 * hw else np.full_like(yy, (z0 + z1) / 2.0)
    return (xx - cx) ** 2 + (yy - zc) ** 2 <= hw * hw


def ellipse(H, W, cx, cz, rx, rz):
    yy, xx = np.mgrid[0:H, 0:W]
    return ((xx - cx) / max(rx, 1e-6)) ** 2 + ((yy - cz) / max(rz, 1e-6)) ** 2 <= 1


def down(mask):
    """超采样蒙版 → 抗锯齿的不透明度（0～1）"""
    H, W = mask.shape
    h, w = H // SS, W // SS
    m = mask[:h * SS, :w * SS].astype(np.float64)
    return m.reshape(h, SS, w, SS).mean((1, 3))


def crop(alpha):
    """裁到有东西的那一块：(x, y, 图) 或 None"""
    ys, xs = np.nonzero(alpha > 0.02)
    if len(xs) == 0:
        return None
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    return int(x0), int(y0), alpha[y0:y1, x0:x1]


def gap_split(parts, order):
    """各块之间留缝：每一块减去别的块往外扩 GAP 的那一圈（外轮廓不动）"""
    out = {}
    st = disk(GAP / 2)
    for k in order:
        if k not in parts:
            continue
        others = np.zeros_like(parts[k])
        for k2 in order:
            if k2 != k and k2 in parts:
                others |= parts[k2]
        out[k] = parts[k] & ~ndimage.binary_dilation(others, st) if others.any() else parts[k]
    return out


def model_file(key):
    stem = re.sub(r'_v\d+$', '', key)
    return os.path.join(ROOT, 'models', 'air', stem + '.glb')


def ad_for_model(key):
    """这个模型对应的 AirDefs（找一架用它的）"""
    for id_, k in IA['alias'].items():
        if k.rstrip('~') == key and id_ in AD:
            return id_, AD[id_]
    for id_, ks in (IA.get('old') or {}).items():   # 换过模型的（12-18 mgg8 那一批）：上一个模型的键在 old 表里
        if id_ in AD and any(k.rstrip('~') == key for k in ks):
            return id_, AD[id_]
    return None, None


def build(key):
    meta = IA['m'][key]
    J, BIN = glbio.read_glb(model_file(key))
    ms = glbio.meshes(J, BIN)
    grp = {}
    for m in ms:
        g = group_of(meta, glbio.part_name(m.node))
        grp.setdefault(g, []).append(m)
    heli = 'rotor' in grp or bool(meta.get('rotor'))
    _, ad = ad_for_model(key)
    keep = [m for g, L in grp.items() if g != 'skip' and g not in ('rotor',) for m in L]
    P = np.concatenate([m.P for m in keep])
    x0, x1, z0, z1 = P[:, 0].min(), P[:, 0].max(), P[:, 2].min(), P[:, 2].max()
    rotors = []
    if heli:
        # 桨盘：每副旋翼按桨毂（支点）分（纵列式 CH-47 前后两副、共轴卡-52 上下两副同一个桨毂）
        hubs = []
        for nm in ('rotor', 'rotor2'):
            r = meta.get(nm)
            if r:
                hubs.append(r['p'])
        RP = np.concatenate([m.P for m in grp.get('rotor', [])]) if grp.get('rotor') else np.zeros((0, 3))
        for h in hubs:
            if len(RP) == 0:
                continue
            d = np.hypot(RP[:, 0] - h[0], RP[:, 2] - h[2])
            near = d < (d.max() + 1e-6)
            # 纵列式：每个顶点归最近的桨毂
            if len(hubs) > 1 and abs(hubs[0][2] - hubs[1][2]) > 2:
                dd = [np.hypot(RP[:, 0] - hh[0], RP[:, 2] - hh[2]) for hh in hubs]
                near = np.argmin(np.stack(dd), 0) == hubs.index(h)
            R = float(d[near].max()) if near.any() else 0.0
            if R <= 0:
                continue
            rotors.append({'p': h, 'R': R, 'pts': RP[near]})
        for r in rotors:
            x0, x1 = min(x0, r['p'][0] - r['R']), max(x1, r['p'][0] + r['R'])
            z0, z1 = min(z0, r['p'][2] - r['R']), max(z1, r['p'][2] + r['R'])
    span, length = x1 - x0, z1 - z0
    S = D * SS / max(span, length)
    M = 2 * SS
    W = int(math.ceil(span * S)) + 2 * M
    H = int(math.ceil(length * S)) + 2 * M
    W, H = W + (-W) % SS, H + (-H) % SS
    ox, oz = x0 - M / S, z0 - M / S
    ras = Raster(ox, oz, S, W, H)
    cx = (0 - ox) * S   # 中线（x = 0）在图里的列

    def px(x):
        return (x - ox) * S

    def pz(z):
        return (z - oz) * S
    body = ras.cover(grp.get('body', []))
    wl = ras.cover(grp.get('wl', []))
    wr = ras.cover(grp.get('wr', []))
    can = ras.cover(grp.get('canopy', []))
    ctrl = {}
    for g, L in grp.items():
        if g.startswith('ctrl:'):
            ctrl[g[5:]] = ras.cover(L)
    trot = ras.cover(grp.get('trotor', []))
    surf = meta.get('surf') or {}
    allm = body | wl | wr | can | trot
    for c in ctrl.values():
        allm |= c
    # 去掉细得看不见的东西（空速管、天线、翼尖挂架的细杆）：开运算（半径约 0.3 个像素）
    allm = ndimage.binary_opening(allm, disk(SS * 0.35)) | ndimage.binary_opening(can, disk(1))
    layers, info = {}, {'heli': heli}
    yy = np.arange(H)[:, None]
    xx = np.arange(W)[None, :]
    pit = meta.get('pit')
    pits = pit if (pit and isinstance(pit[0], list)) else ([pit] if pit else [])
    if not heli:
        th = ras.thick(grp.get('body', []) + grp.get('canopy', []))
        cen = int(round(cx))
        colv = th[:, max(0, cen - 2):cen + 3].max(1)
        zs = np.nonzero(body[:, max(0, cen - 2):cen + 3].any(1))[0]
        mid = colv[zs[0] + (zs[-1] - zs[0]) // 5: zs[-1] - (zs[-1] - zs[0]) // 5] if len(zs) else colv
        tref = float(np.median(mid[mid > 0])) if (mid > 0).any() else 1.0
        core = (body | can) & (th >= 0.42 * tref)
        core = ndimage.binary_opening(core, disk(max(2, 0.45 * S)))   # 垂尾、细梁去掉（俯视只是一道线）
        lab, n = ndimage.label(core)
        keepL = set()
        for zc in range(H):   # 中线穿过的块都算机身
            v = lab[zc, cen]
            if v:
                keepL.add(v)
        core = np.isin(lab, list(keepL)) if keepL else core
        # 每一行机身的左右边：这一行里核心块最左、最右在哪（苏-27 一族中线上是薄的尾刺、两边是发动机舱——也算机身），
        #   沿机身方向中位数平滑（进气道、机背鼓包不乱跳）
        hwl = np.zeros(H)
        hwr = np.zeros(H)
        for r in range(H):
            xs = np.nonzero(core[r])[0]
            if len(xs):
                hwl[r], hwr[r] = max(0, cen - xs.min()), max(0, xs.max() - cen)
        win = max(3, int(0.05 * H) | 1)
        hwl = ndimage.uniform_filter1d(ndimage.median_filter(hwl, win), max(3, int(0.03 * H)))
        hwr = ndimage.uniform_filter1d(ndimage.median_filter(hwr, win), max(3, int(0.03 * H)))
        # 机头、尾锥（薄，够不上「厚」）：中线上那一段整段算机身（不比机身最宽处还宽的话）
        maxhw = max(hwl.max(), hwr.max(), 2 * SS)
        for r in range(H):
            if core[r, cen] or not allm[r, cen]:
                continue
            row = allm[r]
            a = cen
            while a > 0 and row[a - 1]:
                a -= 1
            b = cen
            while b < W - 1 and row[b + 1]:
                b += 1
            if cen - a <= maxhw and b - cen <= maxhw:
                hwl[r], hwr[r] = max(hwl[r], cen - a), max(hwr[r], b - cen)
        flying = bool(ad and (ad.get('flyingWing') or ad.get('tailless')))
        if flying:   # 飞翼（B-2、X-47B）：整块都厚——机身只算中间一条（翼展的两成多），不然机头那几行整行都成了机身
            cap = 0.11 * W
            hwl, hwr = np.minimum(hwl, cap), np.minimum(hwr, cap)
        fus = (allm & (xx >= cx - hwl[:, None] - 0.5) & (xx <= cx + hwr[:, None] + 0.5)) & ~wl & ~wr
        # 尾翼从哪一行起：尾翼的舵面（平尾 / 升降舵 / 方向舵 / 全动垂尾 / V 尾）往前 4% 机长
        tailS = np.zeros_like(body)
        canS = np.zeros_like(body)
        wingS = np.zeros_like(body)
        for g, m in ctrl.items():
            k = (surf.get(g) or {}).get('k')
            if k == 'can':
                canS |= m
            elif k in TAIL_K:
                tailS |= m
            else:
                wingS |= m
        tz = np.nonzero(tailS.any(1))[0]
        noSurf = not surf
        if len(tz):
            zt0 = tz.min() - 0.04 * H
        elif meta.get('tails') and not flying:
            zt0 = pz(meta['tails']['p'][2]) - 0.16 * H
        else:
            zt0 = None   # 飞翼（B-2、X-47B）：没有尾翼——后缘中间那一截当尾翼（升降副翼 / 「海狸尾」）
        wl0, wr0 = wl, wr
        if noSurf and zt0 is not None:   # 没有舵面元数据的（歼-15T）：外翼切块按 x 切的，平尾的外段也在里面——尾翼起点以后的归尾翼
            wl0, wr0 = wl & (yy < zt0), wr & (yy < zt0)
        rest = allm & ~fus & ~can
        lab, n = ndimage.label(rest)
        wingL = wl0.copy()
        wingR = wr0.copy()
        tail = np.zeros_like(body)
        for i in range(1, n + 1):
            comp = lab == i
            ys, xs = np.nonzero(comp)
            czm, cxm = ys.mean(), xs.mean()
            isWing = bool((comp & (wl0 | wr0 | wingS)).any())
            isTail = bool((comp & (tailS | canS)).any())
            # 没有舵面元数据的模型（F-15、F-14、歼-15T）：机翼、平尾、尾撑连成一整块——跨过尾翼起点的，前后两截分开
            if not isWing and not isTail and zt0 is not None and (ys >= zt0).mean() > 0.08 and (ys < zt0).mean() > 0.08:
                isWing = isTail = True
            wE, tE = comp & (wl0 | wr0 | wingS), comp & tailS
            if isWing and isTail and wE.any() and tE.any():
                # 机翼和尾翼连成一块（苏-57 的机翼接着尾撑、平尾）：每个像素离副翼 / 襟翼近算机翼，离平尾 / 垂尾近算尾翼
                dW = ndimage.distance_transform_edt(~wE)
                dT = ndimage.distance_transform_edt(~tE)
                t = comp & (dT < dW)
                tail |= t
                comp = comp & ~t
                ys, xs = np.nonzero(comp)
                if len(xs) == 0:
                    continue
                cxm = xs.mean()
                isTail = False
            elif isWing and isTail:   # 没有舵面元数据、跨过尾翼起点的（F-15）：按每个像素在尾翼起点前后分
                if zt0 is not None:
                    t = comp & (yy >= zt0)
                    tail |= t
                    comp = comp & ~t
                    ys, xs = np.nonzero(comp)
                    if len(xs) == 0:
                        continue
                    cxm = xs.mean()
                isTail = False
            if isTail or (not isWing and zt0 is not None and czm >= zt0):
                tail |= comp
            elif cxm < cx:
                wingL |= comp
            else:
                wingR |= comp
        tail |= canS & ~fus
        if zt0 is None:   # 飞翼：后缘中间那一截
            zs = np.nonzero(allm.any(1))[0]
            zb = zs.max() - 0.16 * (zs.max() - zs.min())
            band = (yy >= zb) & (np.abs(xx - cx) <= 0.12 * W)
            tail = allm & band & ~can
            fus = fus & ~tail
            wingL &= ~tail
            wingR &= ~tail
        wingL &= ~fus & ~tail
        wingR &= ~fus & ~tail & ~wingL
        parts = gap_split({'fuse': fus & ~can, 'wingL': wingL, 'wingR': wingR, 'tail': tail}, ['fuse', 'wingL', 'wingR', 'tail'])
        layers.update(parts)
        # 舵面：左翼、右翼、尾翼、鸭翼各一张（一张整机大小的太费图集）
        cl, cr, ct = np.zeros_like(body), np.zeros_like(body), np.zeros_like(body)
        for g, m in ctrl.items():
            k = (surf.get(g) or {}).get('k')
            s = (surf.get(g) or {}).get('s', 0)
            if k in TAIL_K:
                ct |= m
            elif s < 0 or (s == 0 and np.nonzero(m)[1].mean() < cx if m.any() else False):
                cl |= m
            else:
                cr |= m
        st = disk(1)
        for nm, m in (('ctrlL', cl), ('ctrlR', cr), ('ctrlT', ct)):
            m = ndimage.binary_erosion(m & allm, st)
            if m.sum() > SS * SS * 2:
                layers[nm] = m
        # 发动机：尾喷口往前一段（机长 24%），宽 = 喷口直径；裁在机体里面
        noz = [list(n) for n in (meta.get('noz') or [])]
        if not noz and ad and ad.get('eng'):
            # 没量尾喷口的模型（B-2、X-47B、MQ-9）：AirDefs 的发动机位置按机长 / 翼展换算到模型坐标
            Lm, Wm = length, span
            cz = (z0 + z1) / 2
            for e in ad['eng']:
                noz.append([e['x'] * Wm / max(ad.get('W', Wm), 1), 0, cz + e['z'] * Lm / max(ad.get('L', Lm), 1), e['r'] * Lm / max(ad.get('L', Lm), 1)])
        engs = {'engL': np.zeros_like(body), 'engR': np.zeros_like(body), 'engC': np.zeros_like(body)}
        elen = 0.24 * (z1 - z0) * S
        for n in noz:
            nx, nz, nr = px(n[0]), pz(n[2]), max(n[3] * S * 1.05, 0.9 * SS)
            cap = capsule(H, W, nx, nz - elen, nz, nr) & allm
            k = 'engC' if abs(n[0]) < 0.2 * max(n[3], 0.5) or abs(n[0]) < 0.25 else ('engL' if n[0] < 0 else 'engR')
            engs[k] |= cap
        for k, m in engs.items():
            if m.any():
                layers[k] = ndimage.binary_erosion(m, disk(1))
        # 油箱：座舱后面到发动机前面，机身中间一条
        zp = pz(np.mean([p[2] for p in pits])) if pits else (np.nonzero(fus.any(1))[0].min() + 0.22 * H)
        ze = min([pz(n[2]) - elen for n in noz]) if noz else zp + 0.45 * H
        za, zb = zp + 0.08 * H, ze - 0.02 * H
        if zb - za > 0.08 * H:
            rows = np.arange(H)
            mid_r = rows[(rows > za) & (rows < zb)]
            hw = np.median(np.minimum(hwl[mid_r], hwr[mid_r])) if len(mid_r) else 0.1 * W
            fuel = capsule(H, W, cx, za, zb, max(0.55 * hw, 1.2 * SS)) & fus
            if fuel.any():
                layers['fuel'] = ndimage.binary_erosion(fuel, disk(1))
        # 座舱盖：模型切出来的那块；没有的按飞行员头的位置画一个椭圆；连头的位置都没量的（F-14、F-15、轰-6K、B-2）放在机头往后 15% 处；
        #   无人机（AirDefs drone）不画
        pm = can & allm
        if pm.sum() < SS * SS * 4 and not (ad and ad.get('drone')):
            fz = np.nonzero(fus.any(1))[0]
            spots = [(px(p[0]), pz(p[2])) for p in pits]
            if not spots and len(fz):
                spots = [(cx, fz.min() + 0.15 * (fz.max() - fz.min()))]
            pm = np.zeros_like(body)
            for sx, sz in spots:
                r = max(0.55 * (hwl[int(np.clip(sz, 0, H - 1))] or 0.06 * W), 1.5 * SS)
                pm |= ellipse(H, W, sx, sz, r * 0.9, 0.05 * H)
            pm &= fus
        if pm.any() and not (ad and ad.get('drone')):
            layers['pilot'] = pm
    else:
        # 直升机：座舱 / 机身和尾梁——从桨毂往后，机身宽度掉到最宽处四成以下的那一行起算尾梁
        bb = (body | trot) & allm
        cen = int(round(px(rotors[0]['p'][0]))) if rotors else int(round(cx))
        hw = np.zeros(H)
        for r in range(H):
            row = bb[r]
            if not row.any():
                continue
            xs = np.nonzero(row)[0]
            j = xs[np.argmin(np.abs(xs - cen))]
            a = j
            while a > 0 and row[a - 1]:
                a -= 1
            b = j
            while b < W - 1 and row[b + 1]:
                b += 1
            hw[r] = (b - a) / 2.0
        zh = int(np.clip(pz(rotors[-1]['p'][2] if rotors else (z0 + z1) / 2), 0, H - 1))
        cab = hw[max(0, zh - int(0.25 * H)):min(H, zh + int(0.1 * H))]
        hmax = float(np.percentile(cab[cab > 0], 75)) if (cab > 0).any() else float(hw.max())
        ztail = H - 1
        run = 0
        for r in range(zh, H):
            if 0 < hw[r] < 0.42 * hmax:
                run += 1
                if run >= max(3, int(0.02 * H)):
                    ztail = r - run + 1
                    break
            else:
                run = 0
        if ztail >= H - 1:   # 找不到细的尾梁（卡-58、CH-47）：机身最后两成算尾段
            zs = np.nonzero(bb.any(1))[0]
            ztail = int(zs.max() - 0.2 * (zs.max() - zs.min())) if len(zs) else H - 1
        tail = bb & (yy >= ztail)
        fus = bb & ~tail
        parts = gap_split({'fuse': fus & ~can, 'tail': tail}, ['fuse', 'tail'])
        layers.update(parts)
        # 发动机：桨毂两边各一台（机身最宽处的三成往外），桨毂前一点到后面 15% 机长
        hx = px(rotors[0]['p'][0]) if rotors else cx
        hz = pz(rotors[0]['p'][2]) if rotors else H / 2
        if len(rotors) > 1 and abs(rotors[0]['p'][2] - rotors[1]['p'][2]) > 2:   # 纵列式：发动机在后桨塔两边
            hz = pz(max(r['p'][2] for r in rotors))
        er = max(0.22 * hmax, 1.2 * SS)
        eng = (capsule(H, W, hx - 0.42 * hmax, hz - 0.04 * H, hz + 0.14 * H, er) | capsule(H, W, hx + 0.42 * hmax, hz - 0.04 * H, hz + 0.14 * H, er)) & fus
        if eng.any():
            layers['eng'] = ndimage.binary_erosion(eng, disk(1))
        fuel = capsule(H, W, hx, hz - 0.02 * H, hz + 0.12 * H, max(0.3 * hmax, 1.2 * SS)) & fus & ~eng
        if fuel.any():
            layers['fuel'] = ndimage.binary_erosion(fuel, disk(1))
        if pits:
            pm = np.zeros_like(body)
            for p in pits:
                pm |= ellipse(H, W, px(p[0]), pz(p[2]), max(0.6 * hmax, 1.5 * SS), 0.055 * H)
            pm &= fus
        else:
            zs = np.nonzero(fus.any(1))[0]
            zn = zs.min() if len(zs) else 0
            pm = ellipse(H, W, hx, zn + 0.1 * H, max(0.6 * hmax, 1.5 * SS), 0.075 * H) & fus
        if (can & allm).sum() > SS * SS * 4:
            pm = can & allm
        if pm.any():
            layers['pilot'] = pm
        # 旋翼：桨毂、半径、几片桨叶（离桨毂 0.6～0.9 R 的顶点按角度分堆）、桨叶宽、第一片的角度
        for r in rotors:
            pts = r['pts']
            d = np.hypot(pts[:, 0] - r['p'][0], pts[:, 2] - r['p'][2])
            sel = (d > 0.6 * r['R']) & (d < 0.95 * r['R'])
            ang = np.radians(np.degrees(np.arctan2(pts[sel, 0] - r['p'][0], -(pts[sel, 2] - r['p'][2]))) % 360)
            # 几片桨叶：n 片均布的桨叶，角度的 n 阶圆周矩 |mean(e^{inθ})| 接近 1（2n、3n 阶也是）——取够大的里面最小的那个 n
            sc = {n: abs(np.exp(1j * n * ang).mean()) if len(ang) else 0 for n in range(2, 9)}
            top = max(sc.values()) if sc else 0
            nb = min([n for n, v in sc.items() if v >= 0.72 * top] or [4])
            ph = float(np.degrees(np.angle(np.exp(1j * nb * ang).mean())) / nb) % (360.0 / nb) if len(ang) else 0.0
            # 桨叶宽：0.75 R 那一圈上被桨叶盖住的角度 ÷ 片数 × 半径
            ring = (d > 0.7 * r['R']) & (d < 0.8 * r['R'])
            a2 = (np.degrees(np.arctan2(pts[ring, 0] - r['p'][0], -(pts[ring, 2] - r['p'][2]))) % 360).astype(int)
            hist = np.zeros(360, bool)
            hist[a2 % 360] = True
            wdeg = hist.sum() / max(nb, 1) if hist.any() else 6
            chord = max(1.0, math.radians(max(wdeg - 1, 2)) * 0.75 * r['R'] * S / SS)
            info.setdefault('rotors', []).append({'x': round(px(r['p'][0]) / SS, 2), 'y': round(pz(r['p'][2]) / SS, 2),
                                                  'r': round(r['R'] * S / SS, 2), 'n': int(nb), 'w': round(min(chord, 0.09 * r['R'] * S / SS + 1), 2),
                                                  'a': round(ph, 1)})
    info['w'], info['h'] = W // SS, H // SS
    out = {}
    for k, m in layers.items():
        c = crop(down(m))
        if c:
            out[k] = c
    # 整机剪影（自己那架、兵种图标用）
    sil = allm.copy()
    info['sil'] = sil
    info['S'] = S
    info['ox'], info['oz'] = ox, oz
    return out, info, grp, ras, meta


def icon(mask, n, add=None):
    """剪影 → n × n 的图标（留 1 像素边、居中、按长边缩放；细东西先去掉）；add：去细东西以后再叠上去的（直升机的桨盘圈）"""
    full = mask | add if add is not None else mask
    ys, xs = np.nonzero(full)
    sl = (slice(ys.min(), ys.max() + 1), slice(xs.min(), xs.max() + 1))
    m = mask[sl]
    h, w = m.shape
    side = max(h, w)
    # 细于 0.5 个图标像素的去掉（空速管、天线）
    k = side / (n - 2)
    if k > 2:
        m = ndimage.binary_opening(m, disk(max(1, 0.35 * k)))
    if add is not None:
        m = m | add[sl]
    im = Image.fromarray((m * 255).astype(np.uint8), 'L')
    sc = (n - 2) / side
    tw, th = max(1, int(round(w * sc))), max(1, int(round(h * sc)))
    im = im.resize((tw, th), Image.LANCZOS if sc < 1 else Image.BILINEAR)
    out = Image.new('L', (n, n), 0)
    out.paste(im, ((n - tw) // 2, (n - th) // 2))
    return np.asarray(out).astype(np.float64) / 255.0


# ---------------------------------------------------------------- 编码：4 位不透明度 + 游程
def encode(alpha):
    """0x00 n：n 个透明；0x0F n：n 个不透明；0x01～0x0E：一个半透明像素（不透明度 = 值 / 15）"""
    q = np.clip(np.rint(alpha * 15), 0, 15).astype(np.uint8).reshape(-1)
    out = bytearray()
    i, n = 0, len(q)
    while i < n:
        v = q[i]
        if v == 0 or v == 15:
            j = i
            while j < n and q[j] == v and j - i < 255:
                j += 1
            out += bytes((int(v), j - i))
            i = j
        else:
            out.append(int(v))
            i += 1
    return base64.b64encode(bytes(out)).decode()


# ---------------------------------------------------------------- 图集
def pack(items):
    """items：[(名字, alpha)] → { 名字: (张, x, y, w, h) }、图集列表（按高度排的货架式装箱）"""
    order = sorted(items, key=lambda it: (-it[1].shape[0], -it[1].shape[1]))
    sheets, where = [], {}
    cur, x, y, rowh = None, 0, 0, 0
    for nm, a in order:
        h, w = a.shape
        cw, ch = w + 2 * PAD, h + 2 * PAD
        if cur is None or x + cw > SHEET:
            x, y, rowh = 0, y + rowh, 0
        if cur is None or y + ch > SHEET:
            cur = np.zeros((SHEET, SHEET), np.float64)
            sheets.append(cur)
            x, y, rowh = 0, 0, 0
        cur[y + PAD:y + PAD + h, x + PAD:x + PAD + w] = a
        where[nm] = (len(sheets) - 1, x + PAD, y + PAD, w, h)
        x += cw
        rowh = max(rowh, ch)
    return where, sheets


def write_glb_multi(sheets, path, keys, sig):
    """几张图集写进一个 GLB：每张一块方片 N_<键>__Body（贴着那张图），再加一块记号片 N_uiairtopsig<sig>__Body"""
    G = dict(asset=dict(version='2.0', generator='tools/models/airtop.py'), scene=0, scenes=[dict(nodes=[])], nodes=[], meshes=[], accessors=[],
             bufferViews=[], buffers=[], materials=[], textures=[], images=[], samplers=[dict(magFilter=9729, minFilter=9729, wrapS=33071, wrapT=33071)])
    blob = bytearray()

    def add_view(data, target=None):
        while len(blob) % 4:
            blob.append(0)
        o = len(blob)
        blob.extend(data)
        v = dict(buffer=0, byteOffset=o, byteLength=len(data))
        if target:
            v['target'] = target
        G['bufferViews'].append(v)
        return len(G['bufferViews']) - 1

    def add_acc(arr, typ, comp, target=None, minmax=False):
        a = np.ascontiguousarray(arr)
        d = dict(bufferView=add_view(a.tobytes(), target), componentType=comp, count=int(a.shape[0]), type=typ)
        if minmax:
            d['min'] = a.min(0).tolist()
            d['max'] = a.max(0).tolist()
        G['accessors'].append(d)
        return len(G['accessors']) - 1

    def quad(name, mat, dx):
        Sz = 10.0
        P = np.array([[-Sz + dx, 0, -Sz / 2], [Sz + dx, 0, -Sz / 2], [Sz + dx, 0, Sz / 2], [-Sz + dx, 0, Sz / 2]], np.float32)
        Nn = np.tile(np.array([0, 1, 0], np.float32), (4, 1))
        U = np.array([[0, 0], [1, 0], [1, 1], [0, 1]], np.float32)
        T = np.array([0, 2, 1, 0, 3, 2], np.uint32)
        prim = dict(attributes=dict(POSITION=add_acc(P, 'VEC3', 5126, 34962, True), NORMAL=add_acc(Nn, 'VEC3', 5126, 34962),
                                    TEXCOORD_0=add_acc(U, 'VEC2', 5126, 34962)), indices=add_acc(T, 'SCALAR', 5125, 34963))
        if mat is not None:
            prim['material'] = mat
        G['meshes'].append(dict(name=name, primitives=[prim]))
        G['nodes'].append(dict(name=name, mesh=len(G['meshes']) - 1, translation=[0.0, 0.0, 0.0]))
        G['scenes'][0]['nodes'].append(len(G['nodes']) - 1)
    for i, (sheet, key) in enumerate(zip(sheets, keys)):
        rgba = np.zeros(sheet.shape + (4,), np.uint8)
        rgba[:, :, :3] = 255
        rgba[:, :, 3] = np.clip(np.rint(sheet * 255), 0, 255).astype(np.uint8)
        b = io.BytesIO()
        Image.fromarray(rgba, 'RGBA').save(b, 'PNG', optimize=True)
        G['images'].append(dict(bufferView=add_view(b.getvalue()), mimeType='image/png'))
        G['textures'].append(dict(source=i, sampler=0))
        G['materials'].append(dict(name=key, alphaMode='BLEND', doubleSided=True,
                                   pbrMetallicRoughness=dict(baseColorTexture=dict(index=i), metallicFactor=0.0, roughnessFactor=1.0)))
        quad('N_%s__Body' % key, i, i * 25.0)
    # 记号片：不贴图（Imports.lua 收成 Imported.Scenery.uiairtopsig<sig>；HudArt.lua 找不到它就当图集没导入 / 是旧的）
    G['materials'].append(dict(name='sig', pbrMetallicRoughness=dict(baseColorFactor=[1, 1, 1, 1], metallicFactor=0.0, roughnessFactor=1.0)))
    quad('N_uiairtopsig%s__Body' % sig, len(G['materials']) - 1, -40.0)
    while len(blob) % 4:
        blob.append(0)
    G['buffers'].append(dict(byteLength=len(blob)))
    js = json.dumps(G, separators=(',', ':')).encode()
    js += b' ' * ((4 - len(js) % 4) % 4)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb') as f:
        f.write(struct.pack('<4sII', b'glTF', 2, 12 + 8 + len(js) + 8 + len(blob)))
        f.write(struct.pack('<I4s', len(js), b'JSON'))
        f.write(js)
        f.write(struct.pack('<I4s', len(blob), b'BIN\x00'))
        f.write(bytes(blob))


def main():
    only = os.environ.get('ONLY')
    keys = {k.rstrip('~') for k in IA['alias'].values()}
    # 换过模型的型号（12-18：歼-10、歼-11、歼-16、歼-8、歼-6、苏-35、苏-57、T-50、米格-29 换成 mgg8 的模型，文件名不一样）：
    #   没导入新模型的照旧用上一个模型（ImportedAir 的 old 表第一项）——它的俯视图也留着（原来只做现在的键，12-18 以后这九型的损伤图没了）
    stem = lambda k: re.sub(r'_v\d+$', '', k.rstrip('~'))
    for id_, ks in (IA.get('old') or {}).items():
        cur = IA['alias'].get(id_)
        for k in ks:
            if cur and stem(k) != stem(cur):
                if k.rstrip('~') in IA['m'] and os.path.exists(model_file(k.rstrip('~'))):
                    keys.add(k.rstrip('~'))
                break
    keys = sorted(keys)
    if only:
        keys = [k for k in keys if k in only.split(',')]
    models, images, sils = {}, [], {}
    for key in keys:
        if not os.path.exists(model_file(key)):
            print('没有模型文件：', key)
            continue
        parts, info, grp, ras, meta = build(key)
        rec = {'w': info['w'], 'h': info['h'], 'heli': info['heli'], 'parts': {}}
        if info.get('rotors'):
            rec['rotors'] = info['rotors']
        for k, (x, y, a) in parts.items():
            nm = '%s/%s' % (key, k)
            images.append((nm, a))
            rec['parts'][k] = (x, y)
        sil = info['sil']
        ring = None
        if info['heli']:   # 自己那架的直升机：整机剪影 + 一圈桨盘（细环，32 像素的图标里一个像素宽）
            H, W = sil.shape
            yy, xx = np.mgrid[0:H, 0:W]
            ring = np.zeros_like(sil)
            for r in info.get('rotors', []):
                rr = r['r'] * SS
                d = np.hypot(xx - r['x'] * SS, yy - r['y'] * SS)
                ring |= (d <= rr) & (d >= rr * 0.93)
        sils[key] = sil
        a = icon(sil, SELF, ring)
        images.append(('%s/self' % key, a))
        models[key] = rec
        print('%-10s %3d × %3d  %s%s' % (key, rec['w'], rec['h'], ' '.join(sorted(rec['parts'])), ('  旋翼 %d 副' % len(rec['rotors'])) if rec.get('rotors') else ''))
    # 兵种图标：都是俯视（小地图上跟着航向转）；直升机 = 机身 + 四片桨叶摆成「X」（16 像素里认得出是直升机）
    for c, src in CLS_SRC.items():
        if src not in sils:   # 兵种图标照的那一型换了模型键（苏-35 → su35m_v2）：按现在的别名找
            src = IA['alias'].get(re.sub(r'_v\d+$', '', src), src).rstrip('~')
        m = sils[src]
        add = None
        if c == 'heli':
            q = models[src]['rotors'][0]
            im = Image.new('L', (m.shape[1], m.shape[0]), 0)
            dr = ImageDraw.Draw(im)
            hx, hy, R = q['x'] * SS, q['y'] * SS, q['r'] * SS * 0.92
            for i in range(4):
                an = math.radians(45 + 90 * i)
                dr.line([hx, hy, hx + R * math.sin(an), hy - R * math.cos(an)], fill=255, width=int(max(3, 0.1 * R)))
            add = np.asarray(im) > 127
        for n in CLS:
            images.append(('cls/%s%d' % (c, n), icon(m, n, add)))
    where, sheets = pack(images)
    sig = hashlib.sha1(json.dumps(sorted(where.items())).encode()).hexdigest()[:8]
    keys_sheet = ['uiairtop%d' % i for i in range(len(sheets))]
    write_glb_multi(sheets, OUT_GLB, keys_sheet, sig)
    enc = {nm: encode(a) for nm, a in images}
    L = ['--!optimize 2',
         '-- 自动生成（tools/models/airtop.py），别手改：飞机俯视图（用户 12-06「飞机小图标太假」）——每架飞机的原模型从正上方投影、按零件分层',
         '--   m[模型键] = { w, h 损伤图多大（像素，机头朝上）, heli, parts[层] = { x, y 在损伤图里的左上角 }, rotors（直升机）= { { x, y 桨毂, r 半径, n 几片, w 桨叶宽, a 第一片的角度 } } }',
         '--     层：fuse 机身、wingL / wingR 左右机翼、tail 尾翼（鸭翼也算）、ctrlL / ctrlR / ctrlT 舵面、engL / engR / engC 发动机、fuel 油箱、pilot 座舱盖',
         '--   cls：兵种图标（都是俯视、机头朝上：fighter 苏-35、attacker A-10、bomber 轰-6K、heli UH-60 + 四片桨叶）16、32 像素；<模型键>/self：自己那架的整机剪影（32 像素）',
         '--   at[名字] = { 张, x, y, w, h }：图集 models/ui/airtop.glb（N_uiairtop<张>__Body）里的位置；sig：图集记号（N_uiairtopsig<sig>__Body）',
         '--   d[名字]：没导入图集时现解（EditableImage）——0x00 n 透明 n 个、0x0F n 不透明 n 个、别的一个字节一个半透明像素（值 / 15）',
         'return {',
         '  sig = "%s",' % sig,
         '  sheets = %d,' % len(sheets),
         '  m = {']
    for key in sorted(models):
        r = models[key]
        ps = ', '.join('%s = { %d, %d }' % (k, x, y) for k, (x, y) in sorted(r['parts'].items()))
        s = '    ["%s"] = { w = %d, h = %d, heli = %s, parts = { %s }' % (key, r['w'], r['h'], 'true' if r['heli'] else 'false', ps)
        if r.get('rotors'):
            s += ', rotors = { %s }' % ', '.join('{ x = %g, y = %g, r = %g, n = %d, w = %g, a = %g }' % (q['x'], q['y'], q['r'], q['n'], q['w'], q['a']) for q in r['rotors'])
        L.append(s + ' },')
    L.append('  },')
    L.append('  at = {')
    for nm in sorted(where):
        s_, x, y, w, h = where[nm]
        L.append('    ["%s"] = { %d, %d, %d, %d, %d },' % (nm, s_, x, y, w, h))
    L.append('  },')
    L.append('  d = {')
    for nm in sorted(enc):
        L.append('    ["%s"] = "%s",' % (nm, enc[nm]))
    L.append('  },')
    L.append('}')
    open(OUT_LUA, 'w', encoding='utf-8').write('\n'.join(L) + '\n')
    print('图 %d 张、图集 %d 张（%s）、AirTop.lua %.0f KB、airtop.glb %.0f KB' % (len(images), len(sheets), sig, os.path.getsize(OUT_LUA) / 1024, os.path.getsize(OUT_GLB) / 1024))
    if PREV:
        os.makedirs(PREV, exist_ok=True)
        for i, s_ in enumerate(sheets):
            Image.fromarray(np.clip(s_ * 255, 0, 255).astype(np.uint8), 'L').save(os.path.join(PREV, 'sheet%d.png' % i))
        preview(models, images, PREV)


COLS = {'fuse': (205, 210, 214), 'wingL': (120, 170, 235), 'wingR': (120, 230, 170), 'tail': (240, 200, 90), 'ctrlL': (255, 110, 110), 'ctrlR': (255, 110, 110),
        'ctrlT': (255, 110, 110), 'engL': (255, 150, 40), 'engR': (255, 150, 40), 'engC': (255, 150, 40), 'eng': (255, 150, 40), 'fuel': (200, 120, 255),
        'pilot': (90, 230, 255)}
ORDER = ['fuse', 'wingL', 'wingR', 'tail', 'ctrlL', 'ctrlR', 'ctrlT', 'fuel', 'engL', 'engR', 'engC', 'eng', 'pilot']


def preview(models, images, out):
    """每架一格：各层按颜色叠起来（看分块对不对），旁边自己那架的剪影"""
    img = dict(images)
    tiles = []
    for key in sorted(models):
        r = models[key]
        W, H = r['w'], r['h']
        t = Image.new('RGBA', (W + 50, max(H, 40) + 16), (28, 30, 34, 255))
        for k in ORDER:
            if k not in r['parts']:
                continue
            a = img['%s/%s' % (key, k)]
            x, y = r['parts'][k]
            col = COLS.get(k, (255, 255, 255))
            lay = Image.new('RGBA', (a.shape[1], a.shape[0]), col + (0,))
            lay.putalpha(Image.fromarray(np.clip(a * 255 * (0.9 if k in ('fuse', 'wingL', 'wingR', 'tail') else 0.85), 0, 255).astype(np.uint8), 'L'))
            t.alpha_composite(lay, (x, y + 14))
        for q in r.get('rotors', []):
            d = ImageDraw.Draw(t)
            d.ellipse([q['x'] - q['r'], q['y'] + 14 - q['r'], q['x'] + q['r'], q['y'] + 14 + q['r']], outline=(255, 255, 255, 90))
            for i in range(q['n']):
                an = math.radians(q['a'] + 360.0 * i / q['n'])
                d.line([q['x'], q['y'] + 14, q['x'] + q['r'] * math.sin(an), q['y'] + 14 - q['r'] * math.cos(an)], fill=(255, 255, 255, 160), width=max(1, int(q['w'])))
        sa = img['%s/self' % key]
        s = Image.fromarray(np.clip(sa * 255, 0, 255).astype(np.uint8), 'L')
        t.paste(Image.new('RGBA', s.size, (255, 255, 255, 255)), (W + 10, 18), s)
        ImageDraw.Draw(t).text((2, 1), key, fill=(255, 255, 255, 255))
        tiles.append(t)
    cols = 8
    cw = max(t.width for t in tiles)
    ch = max(t.height for t in tiles)
    rows = (len(tiles) + cols - 1) // cols
    sheet = Image.new('RGBA', (cols * cw, rows * ch + 80), (16, 16, 18, 255))
    for i, t in enumerate(tiles):
        sheet.alpha_composite(t, ((i % cols) * cw, (i // cols) * ch))
    x = 4
    for nm in sorted(n for n in img if n.startswith('cls/')):
        a = img[nm]
        s = Image.fromarray(np.clip(a * 255, 0, 255).astype(np.uint8), 'L')
        sheet.paste(Image.new('RGBA', s.size, (255, 255, 255, 255)), (x, rows * ch + 20), s)
        big = s.resize((s.width * 2, s.height * 2), Image.NEAREST)
        sheet.paste(Image.new('RGBA', big.size, (255, 255, 255, 255)), (x, rows * ch + 20 + s.height + 4), big)
        x += max(70, s.width * 2 + 8)
    sheet.save(os.path.join(out, 'preview.png'))


if __name__ == '__main__':
    main()
