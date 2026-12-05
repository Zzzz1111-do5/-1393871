# 把 tools/mock/boomshot.lua 导出的一次坦克殉爆重放、画成图——示意图，不是游戏截图（这边没有 Roblox 的渲染器）
#   python3 -I tools/mock/boom_render.py <导出.json> <输出.jpg> [at=0.04,0.15,0.45,1.1,3,9] [w=960] [cols=3] [fov=50] [cam=-50,19,-88] [aim=15] [cam2=-82,36,-146] [aim2=34] [wide=2.5] [dir=<单张存哪>]
#   cam / aim：镜头在车的哪边（格）、看多高；到 wide 秒以后换远一点的 cam2 / aim2（看烟柱）
#   照 Roblox 粒子的规则重放每一颗：出生在发射器零件的体积里，朝 EmissionDirection 按 SpreadAngle 散开，初速、寿命在范围里随机，
#   速度按 Drag 指数衰减（每 1/Drag 秒减半）、加上 Acceleration，开了 WindAffectsDrag 的被风带着走；大小 / 透明度（带起伏）/ 颜色按寿命走曲线；
#   LightEmission 1 是加色（叠起来发白），0 是普通半透明；Brightness 乘在颜色上；ZOffset 往镜头挪；按零件和地面逐像素遮挡。
#   碎块、负重轮按抛物线摆（导出里有出生位置和速度），它们拖的烟带按 Trail 的寿命 / 宽度 / 透明度曲线沿弹道画。
#   点光源照亮地面、零件和受光的烟（LightInfluence）。最后高光溢出一圈（泛光）、压到屏幕能显示的范围。
#   和游戏里不一样的地方（看图的时候心里要有数）：
#     · 贴图是照 VfxLib.TX 里写的样子仿的（柔边圆点、橙褐的火球团、细丝状的火、白烟团、黑烟团、双圈），不是 Roblox 自带的那几张
#     · 车是模拟器里零件拼的替身（游戏里是导入的原模型）；地面是一块平的沙地；天、太阳、雾是随手配的白天
#     · 亮度、泛光、色调映射是估的——火球多白、多亮只能看个大概；形状、大小、颜色走向、先后次序是按真参数算的
import json, math, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter

FONT = '/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc'
SS = int(os.environ.get('SS', '2'))          # 里面按几倍画（抗锯齿）
DT = 1 / 60
G_EFF = 45.0
WIND = np.array([-9.0, 0.0, 5.0])            # 阿哈加尔的风（LightLooks.WIND.hoggar，格 / 秒）
TEXN = 128
DEBUG = os.environ.get('DEBUG') == '1'   # 每颗画了什么记下来（F.dbg）
EXPO = float(os.environ.get('EXPO', '0.7'))   # 自己发光的粒子（火、闪光、火星）整体亮度——估的：游戏里的曝光、色调映射这边不知道


def arg(name, default=None):
    for a in sys.argv[3:]:
        if a.startswith(name + '='):
            return a[len(name) + 1:]
    return default


def norm(v):
    v = np.asarray(v, float)
    return v / (np.linalg.norm(v) + 1e-12)


def lin(c):   # sRGB 0～255 → 线性
    return (np.asarray(c, float) / 255.0) ** 2.2


def keys3(k, u):   # NumberSequence（时间, 值, 起伏…）→ (值, 起伏)
    t, v, e = k[0::3], k[1::3], k[2::3]
    return np.interp(u, t, v), np.interp(u, t, e)


def keysc(k, u):   # ColorSequence（时间, r, g, b…）→ (n, 3) 线性
    t = k[0::4]
    return np.stack([np.interp(u, t, k[1::4]), np.interp(u, t, k[2::4]), np.interp(u, t, k[3::4])], axis=-1) ** 2.2


# ------------------------------------------------------------ 仿的贴图
def fbm(seed, cells=(4, 8, 16, 32), n=TEXN):
    rs = np.random.RandomState(seed)
    out, amp, tot = np.zeros((n, n)), 1.0, 0.0
    for c in cells:
        g = (rs.rand(c + 1, c + 1) * 255).astype(np.uint8)
        out += np.asarray(Image.fromarray(g).resize((n, n), Image.BICUBIC), float) / 255 * amp
        tot += amp
        amp *= 0.5
    return out / tot


def radial(n=TEXN):
    y, x = np.mgrid[0:n, 0:n]
    return np.hypot((x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1)


def sstep(a, b, x):
    t = np.clip((x - a) / (b - a + 1e-9), 0, 1)
    return t * t * (3 - 2 * t)


def rgba(rgb, a):   # rgb：sRGB 0～1（(n,n,3) 或 3 个数），a 0～1 → PIL RGBA
    n = a.shape[0]
    out = np.zeros((n, n, 4), np.uint8)
    out[..., :3] = np.clip(np.broadcast_to(np.asarray(rgb, float), (n, n, 3)) * 255, 0, 255)
    out[..., 3] = np.clip(a * 255, 0, 255)
    return Image.fromarray(out, 'RGBA')


def make_textures():
    r = radial()
    T = {}
    T['implosion'] = [rgba((1, 1, 1), np.clip(1 - r, 0, 1) ** 1.7)]                      # 白色柔边圆点
    core, fire, smoke, soot = [], [], [], []
    for s in range(4):
        n1, n2 = fbm(10 + s), fbm(40 + s, (3, 6, 12, 24))
        edge = 0.80 + 0.55 * (n1 - 0.5)
        a = sstep(edge, edge - 0.30, r) * 0.97
        heat = np.clip(1.08 - r * 0.95 + (n2 - 0.5) * 1.25, 0, 1)[..., None]
        c0, c1, c2 = np.array([0.34, 0.15, 0.07]), np.array([0.96, 0.52, 0.16]), np.array([1.0, 0.86, 0.52])
        col = np.where(heat < 0.45, c0 + (c1 - c0) * (heat / 0.45), c1 + (c2 - c1) * ((heat - 0.45) / 0.55))
        core.append(rgba(col, a))                                                       # 橙褐色翻卷的一团
        n3, n4 = fbm(70 + s, (5, 10, 20, 40)), fbm(100 + s, (3, 6, 12))
        ridge = 1 - np.abs(2 * n3 - 1)
        a = np.clip((ridge - 0.42) * 2.4, 0, 1) * np.clip(1.12 - r * 1.15 + (n4 - 0.5) * 0.5, 0, 1) ** 0.8
        col = np.array([0.42, 0.21, 0.09]) + (np.array([0.78, 0.50, 0.24]) - np.array([0.42, 0.21, 0.09])) * a[..., None]
        fire.append(rgba(col, a))                                                       # 细丝状的火，本身暗褐
        n5, n6 = fbm(130 + s), fbm(160 + s, (3, 6, 12))
        a = np.clip(1.02 - r * 1.08 + (n5 - 0.5) * 0.95, 0, 1) ** 1.15 * 0.33
        smoke.append(rgba((0.86 + 0.14 * n6)[..., None] * np.ones(3), a))               # 白色柔软的一团（最多三成三不透明）
        n7, n8 = fbm(190 + s, (3, 6, 12, 24)), fbm(220 + s, (4, 8, 16))
        a = np.clip(1.05 - r * 1.12 + (n7 - 0.5) * 1.35, 0, 1) ** 0.9 * 0.33
        soot.append(rgba((0.11 + 0.13 * n8)[..., None] * np.array([1.0, 0.97, 0.94]), a))  # 深灰黑、团块明显
    T['core'], T['fire'], T['smoke'], T['soot'] = core, fire, smoke, soot
    ring = np.exp(-((r - 0.9) / 0.035) ** 2) * 0.9 + np.exp(-((r - 0.72) / 0.05) ** 2) * 0.5
    T['shockwave'] = [rgba((1, 1, 1), ring)]                                            # 白色双圈
    rs = np.random.RandomState(7)
    grit = np.zeros((TEXN, TEXN))
    for _ in range(90):
        x, y = rs.randint(8, TEXN - 8, 2)
        grit[y - 1:y + 1, x - 1:x + 1] = 1
    T['sparks'] = [rgba((0.16, 0.13, 0.1), grit)]
    return T


def tex_key(path):
    b = path.split('/')[-1]
    if 'implosion' in b: return 'implosion'
    if 'explosion01_core' in b: return 'core'
    if 'explosion01_smoke' in b: return 'soot'
    if 'shockwave' in b: return 'shockwave'
    if 'fire_sparks' in b: return 'sparks'
    if 'fire_main' in b: return 'fire'
    if 'smoke_main' in b: return 'smoke'
    return 'implosion'


# ------------------------------------------------------------ 零件的形状（同 scene_render.py）
def box_faces(sx, sy, sz):
    x, y, z = sx / 2, sy / 2, sz / 2
    v = np.array([[-x, -y, -z], [x, -y, -z], [x, y, -z], [-x, y, -z], [-x, -y, z], [x, -y, z], [x, y, z], [-x, y, z]])
    return [[v[i] for i in q] for q in [(1, 2, 6, 5), (0, 4, 7, 3), (3, 7, 6, 2), (0, 1, 5, 4), (4, 5, 6, 7), (0, 3, 2, 1)]]


def wedge_faces(sx, sy, sz):
    x, y, z = sx / 2, sy / 2, sz / 2
    a, b, c, d = [-x, -y, -z], [x, -y, -z], [x, -y, z], [-x, -y, z]
    e, f = [-x, y, z], [x, y, z]
    return [[np.array(p) for p in q] for q in ([a, b, c, d], [d, c, f, e], [b, a, e, f], [b, f, c], [a, d, e])]


def cyl_faces(sx, sy, sz, n=14):
    r, h = min(sy, sz) / 2, sx / 2
    ring = [(math.cos(2 * math.pi * k / n) * r, math.sin(2 * math.pi * k / n) * r) for k in range(n)]
    out = []
    for k in range(n):
        (y0, z0), (y1, z1) = ring[k], ring[(k + 1) % n]
        out.append([np.array([-h, y0, z0]), np.array([-h, y1, z1]), np.array([h, y1, z1]), np.array([h, y0, z0])])
    out.append([np.array([h, y, z]) for y, z in ring])
    out.append([np.array([-h, y, z]) for y, z in ring[::-1]])
    return out


def ell_faces(rx, ry, rz, rings=6, segs=10):
    out = []
    for i in range(rings):
        t0, t1 = math.pi * i / rings - math.pi / 2, math.pi * (i + 1) / rings - math.pi / 2
        for k in range(segs):
            p0, p1 = 2 * math.pi * k / segs, 2 * math.pi * (k + 1) / segs
            pt = lambda t, p: np.array([math.cos(t) * math.cos(p) * rx, math.sin(t) * ry, math.cos(t) * math.sin(p) * rz])
            out.append([pt(t0, p0), pt(t1, p0), pt(t1, p1), pt(t0, p1)])
    return out


def faces_of(p):
    sx, sy, sz = p['z']
    k = p.get('k', 'Block')
    if p.get('mesh') == 'Sphere': return ell_faces(sx / 2, sy / 2, sz / 2)
    if k == 'Ball':
        r = min(sx, sy, sz) / 2
        return ell_faces(r, r, r)
    if k == 'Cylinder': return cyl_faces(sx, sy, sz)
    if k == 'WedgePart': return wedge_faces(sx, sy, sz)
    return box_faces(sx, sy, sz)


def axis_rot(axis, ang):
    a = norm(axis)
    K = np.array([[0, -a[2], a[1]], [a[2], 0, -a[0]], [-a[1], a[0], 0]])
    return np.eye(3) + math.sin(ang) * K + (1 - math.cos(ang)) * (K @ K)


# ------------------------------------------------------------ 一帧
class Frame:
    def __init__(self, D, W, H, fov, cam_off, aim_y):
        self.D = D
        self.W, self.H = W * SS, H * SS
        self.c0 = np.array(D['center'], float)
        self.pos = np.array(cam_off, float)
        look = norm(np.array([0, aim_y, 0.0]) - self.pos)
        right = norm(np.cross(look, [0, 1, 0]))
        up = np.cross(right, look)
        self.look, self.right, self.up = look, right, up
        self.f = (self.H / 2) / math.tan(math.radians(fov) / 2)
        self.sun = norm(-look * 0.5 + np.array([0, 0.85, 0]) - right * 0.42)

    def proj(self, p):
        d = np.asarray(p, float) - self.pos
        z = d @ self.look
        zs = np.where(np.abs(z) < 1e-6, 1e-6, z)
        return self.W / 2 + (d @ self.right) / zs * self.f, self.H / 2 - (d @ self.up) / zs * self.f, z

    def lights_at(self, T):
        out = []
        for l in self.D['lights']:
            if abs(l[0] - T) <= DT * 0.51:
                out.append((np.array(l[1:4], float) - self.c0, l[4], l[5], np.array(l[6:9], float) ** 2.2))
        return out

    def ball_cf(self, b, T):   # 物理零件 T 时刻在哪（抛物线，落地停住）
        t = T - b['t']
        p0 = np.array(b['cf'][0:3], float) - self.c0
        R0 = np.array(b['cf'][3:12], float).reshape(3, 3)
        if t <= 0:
            return p0, R0, False
        v = np.array(b['v'], float)
        rest = 0.25
        disc = v[1] * v[1] + 2 * G_EFF * max(p0[1] - rest, 0)
        tl = (v[1] + math.sqrt(disc)) / G_EFF
        tt = min(t, tl)
        p = p0 + v * tt + np.array([0, -0.5 * G_EFF * tt * tt, 0])
        w = np.array(b['w'], float)
        wn = np.linalg.norm(w)
        R = axis_rot(w, wn * tt) @ R0 if wn > 1e-3 else R0
        return p, R, t >= tl

    def render(self, T_rel):
        D, W, H, f = self.D, self.W, self.H, self.f
        T = D['tBoom'] + T_rel
        L = self.lights_at(T)
        # ---------- 天、地
        ys, xs = np.mgrid[0:H, 0:W].astype(np.float32)
        dx, dy = xs + 0.5 - W / 2, -(ys + 0.5 - H / 2)
        dirv = self.look[None, None, :] * f + self.right[None, None, :] * dx[..., None] + self.up[None, None, :] * dy[..., None]
        dn = dirv[..., 1]
        with np.errstate(divide='ignore', invalid='ignore'):
            t = np.where(dn < -1e-4, -self.pos[1] / dn, np.inf)
        ground = np.isfinite(t)
        zg = np.where(ground, t * f, 1e9).astype(np.float32)
        elev = dn / np.linalg.norm(dirv, axis=-1)
        k = np.clip(elev / 0.55, 0, 1)[..., None] ** 0.6
        buf = lin([196, 211, 226])[None, None, :] * (1 - k) + lin([84, 136, 204])[None, None, :] * k
        tt = np.where(ground, t, 0)[..., None]
        hit = self.pos[None, None, :] + dirv * tt
        hx, hz = hit[..., 0], hit[..., 2]
        nz = 0.5 + 0.22 * np.sin(hx * 0.05 + 1.3) * np.cos(hz * 0.043) + 0.14 * np.sin(hx * 0.17 + hz * 0.11) + 0.08 * np.sin(hx * 0.61 - hz * 0.47)
        rs = np.random.RandomState(3)
        grain = rs.normal(0, 0.035, (H, W))
        alb = lin([201, 172, 128])[None, None, :] * (0.86 + 0.26 * nz + grain)[..., None]
        gl = np.full((H, W, 3), 0.92 * max(self.sun[1], 0.2) + 0.30)
        hitL = None
        for lp, lr, lb, lc in L:   # 灯照地面
            d3 = hit - lp[None, None, :]
            dd = np.linalg.norm(d3, axis=-1)
            I = lb * np.clip(1 - dd / lr, 0, 1) ** 2 * np.clip(lp[1] / np.maximum(dd, 1e-3), 0, 1)
            gl = gl + lc[None, None, :] * (I * 0.22)[..., None]
        dist = np.linalg.norm(hit - self.pos[None, None, :], axis=-1)
        fog = (1 - np.exp(-dist / 5200.0))[..., None]
        gcol = alb * gl * (1 - fog) + lin([190, 200, 208])[None, None, :] * fog
        # ---------- 零件（车、掀飞的炮塔、周围的东西）+ 物理零件
        sc = min(D['scenes'], key=lambda s: abs(s['t'] - T_rel))
        plist = []
        for p in sc['parts']:
            if float(p.get('t', 0)) < 0.6:
                plist.append((np.array(p['f'][0:3], float) - self.c0, np.array(p['f'][3:12], float).reshape(3, 3), p, bool(p.get('near'))))
        balls = []
        for b in D['balls']:
            if T >= b['t']:
                bp, bR, landed = self.ball_cf(b, T)
                balls.append((bp, bR, landed))
                plist.append((bp, bR, b, True))
            else:
                balls.append(None)
        polys = []
        shadow = Image.new('L', (W, H), 0)
        sd = ImageDraw.Draw(shadow)
        near = 0.5
        for pos, R, p, isnear in plist:
            base = lin(p['c'])
            mat = p.get('m', '')
            for face in faces_of(p):
                wv = [pos + R @ v for v in face]
                nrm = np.cross(wv[1] - wv[0], wv[2] - wv[0])
                ln = np.linalg.norm(nrm)
                if ln < 1e-9:
                    continue
                nrm = nrm / ln
                cen = sum(wv) / len(wv)
                if np.dot(nrm, self.pos - cen) <= 0:
                    continue
                pr = [self.proj(v) for v in wv]
                if min(q[2] for q in pr) < near:
                    continue
                pts = [(q[0], q[1]) for q in pr]
                depth = float(np.mean([q[2] for q in pr]))
                if mat == 'Neon':
                    col = base * 1.6
                else:
                    lit = 0.30 + 0.22 * (0.5 + 0.5 * nrm[1]) + 0.88 * max(0.0, float(nrm @ self.sun))
                    col = base * lit
                    for lp, lr, lb, lc in L:
                        dv = lp - cen
                        dd = np.linalg.norm(dv)
                        col = col + base * lc * (lb * max(0.0, 1 - dd / lr) ** 2 * max(0.0, float(nrm @ dv) / max(dd, 1e-3)) * 0.22)
                polys.append((depth, pts, col))
                if isnear:   # 影子：沿太阳方向压到地面
                    sh = []
                    for v in wv:
                        g = v - self.sun * (v[1] / max(self.sun[1], 0.2))
                        q = self.proj(g)
                        if q[2] < near:
                            sh = None
                            break
                        sh.append((q[0], q[1]))
                    if sh:
                        sd.polygon(sh, fill=255)
        sm = np.asarray(shadow.filter(ImageFilter.GaussianBlur(1.5 * SS)), np.float32) / 255
        lamp = np.zeros((H, W, 3))
        for lp, lr, lb, lc in L:   # 影子里也照得到爆炸的光
            pass
        gcol = gcol * (1 - 0.52 * sm[..., None] * (1 - fog))
        buf = np.where(ground[..., None], gcol, buf).astype(np.float32)
        zbuf = zg.copy()
        polys.sort(key=lambda r: -r[0])
        pim = Image.new('RGB', (W, H), (0, 0, 0))
        pm = Image.new('L', (W, H), 0)
        pz = Image.new('F', (W, H), 1e9)
        d1, d2, d3 = ImageDraw.Draw(pim), ImageDraw.Draw(pm), ImageDraw.Draw(pz)
        hdr = []   # 太亮（被灯照的）的面：8 位存不下，另记
        for depth, pts, col in polys:
            c8 = np.clip(np.clip(col, 0, 4) ** (1 / 2.2) / (4 ** (1 / 2.2)) * 255, 0, 255).astype(int)   # 存成 0～4 的范围
            d1.polygon(pts, fill=(int(c8[0]), int(c8[1]), int(c8[2])))
            d2.polygon(pts, fill=255)
            d3.polygon(pts, fill=depth)
        pma = np.asarray(pm) > 0
        pza = np.asarray(pz, np.float32)
        pc = (np.asarray(pim, np.float32) / 255 * (4 ** (1 / 2.2))) ** 2.2
        m = pma & (pza < zbuf)
        buf[m] = pc[m]
        zbuf[m] = pza[m]
        # ---------- 粒子
        items = []
        self.dbg = []
        TX = self.TX
        for ei, ev in enumerate(D['events']):
            P = D['props'][int(ev[1])]
            lmax = P['life'][1]
            if ev[0] > T + 1e-9 or T - ev[0] > lmax + DT:
                continue
            n = int(ev[2])
            rate = ev[3] > 0.5
            rs = np.random.RandomState((ei * 7919 + 17) & 0x7fffffff)
            life = rs.uniform(P['life'][0], P['life'][1], n)
            jit = rs.uniform(0, DT, n)
            off = (rs.rand(n, 3) - 0.5) * np.array(ev[17:20], float)[None, :]
            ax = np.radians(rs.uniform(-P['spread'][0], P['spread'][0], n))
            ay = np.radians(rs.uniform(-P['spread'][1], P['spread'][1], n))
            spd = rs.uniform(P['speed'][0], P['speed'][1], n)
            rot0 = rs.uniform(P['rot'][0], P['rot'][1], n)
            rsp = rs.uniform(P['rs'][0], P['rs'][1], n)
            es, et = rs.uniform(-1, 1, n), rs.uniform(-1, 1, n)
            var = rs.randint(0, 4, n)
            t_sp = ev[0] - (jit if rate else np.zeros(n))
            age = T - t_sp
            ok = (age >= 0) & (age < life)
            if not ok.any():
                continue
            R = np.array(ev[8:17], float).reshape(3, 3)
            p0 = np.array(ev[5:8], float) - self.c0
            bid = int(ev[4])
            if P['dir'] == 'Front':
                ld = np.stack([-np.sin(ax) * np.cos(ay), np.sin(ay), -np.cos(ax) * np.cos(ay)], axis=-1)
            elif P['dir'] == 'Bottom':
                ld = np.stack([-np.sin(ax), -np.cos(ax) * np.cos(ay), np.cos(ax) * np.sin(ay)], axis=-1)
            else:
                ld = np.stack([-np.sin(ax), np.cos(ax) * np.cos(ay), np.cos(ax) * np.sin(ay)], axis=-1)
            v0 = (ld * spd[:, None]) @ R.T
            x0 = p0[None, :] + off @ R.T
            if bid > 0 and bid <= len(D['balls']):   # 挂在碎块上的：碎块当时飞到哪就从哪喷
                b = D['balls'][bid - 1]
                for j in range(n):
                    bp, _, _ = self.ball_cf(b, float(t_sp[j]))
                    x0[j] = bp + off[j] @ R.T
            a = np.array(P['acc'], float)
            kd = P['drag'] * math.log(2)
            wind = WIND if (P['wind'] and kd > 0) else np.zeros(3)
            tau = age[:, None]
            if kd > 1e-6:
                vt = wind + a / kd
                e = np.exp(-kd * tau)
                x = x0 + vt * tau + (v0 - vt) * (1 - e) / kd
                v = vt + (v0 - vt) * e
            else:
                x = x0 + v0 * tau + 0.5 * a * tau * tau
                v = v0 + a * tau
            u = np.clip(age / life, 0, 1)
            sv, se = keys3(P['size'], u)
            size = np.maximum(sv + es * se, 0)
            tv, te = keys3(P['tr'], u)
            alpha = 1 - np.clip(tv + et * te, 0, 1)
            col = keysc(P['col'], u)
            sq, _ = keys3(P['squash'], u)
            sx, sy, z = self.proj(x)
            px = size / np.maximum(z, 1e-3) * f
            key = tex_key(P['tex'])
            lf = np.ones((n, 3))
            if P['li'] > 0 and L:
                for lp, lr, lb, lc in L:
                    dd = np.linalg.norm(x - lp[None, :], axis=-1)
                    lf = lf + lc[None, :] * (lb * np.clip(1 - dd / lr, 0, 1) ** 2 * 0.10 * P['li'])[:, None]
            for j in np.nonzero(ok)[0]:
                if z[j] < 2 or alpha[j] <= 0.004 or px[j] < 0.2:
                    continue
                ori = P['ori']
                wpx = hpx = float(px[j])
                ang = float(rot0[j] + rsp[j] * age[j])
                quad = None
                if ori == 'VelocityParallel':
                    q2 = self.proj(x[j] + norm(v[j]) * 0.5)
                    ang = math.degrees(math.atan2(q2[1] - sy[j], q2[0] - sx[j]))
                    s = float(sq[j])
                    wpx, hpx = wpx * 2.0 ** (-s), hpx * 2.0 ** (s)      # 负的压扁：顺着速度拉长
                elif ori == 'VelocityPerpendicular':
                    vn = norm(v[j]) if np.linalg.norm(v[j]) > 1e-6 else np.array([0, 1.0, 0])
                    e1 = norm(np.cross(vn, [1, 0, 0]) if abs(vn[0]) < 0.9 else np.cross(vn, [0, 0, 1]))
                    e2 = np.cross(vn, e1)
                    h = float(size[j]) / 2
                    cs = [x[j] + e1 * h * sa + e2 * h * sb for sa, sb in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
                    pr = [self.proj(c) for c in cs]
                    if min(q[2] for q in pr) < 2:
                        continue
                    quad = [(float(q[0]), float(q[1])) for q in pr]
                else:
                    s = float(sq[j])
                    if abs(s) > 1e-6:
                        wpx, hpx = wpx * 2.0 ** (-s), hpx * 2.0 ** (s)
                tex = TX[key][int(var[j]) % len(TX[key])]
                rgbm = col[j] * P['bright'] * (lf[j] if P['li'] > 0 else EXPO)
                items.append((float(z[j]) - P['zo'], tex, float(sx[j]), float(sy[j]), wpx, hpx, ang, float(alpha[j]), rgbm, P['le'], quad))
                if DEBUG: self.dbg.append((P['host'], round(float(sx[j]) / SS), round(float(sy[j]) / SS), round(wpx / SS), round(float(alpha[j]), 2), P['le'], round(float(age[j]), 2), [round(float(c), 1) for c in x[j]]))
        # 碎块拖的烟带（Trail）：沿抛物线一团团画
        for tr in D['trails']:
            b = D['balls'][int(tr['ball']) - 1]
            t = T - b['t']
            if t <= 0:
                continue
            Lf = tr['life']
            key = tex_key(tr['tex']) if tr['tex'] else 'implosion'
            age = 0.0
            k = 0
            vb = max(float(np.linalg.norm(b['v'])), 20.0)
            while age < min(Lf, t) and k < 400:
                bp, _, landed = self.ball_cf(b, T - age)
                u = age / Lf
                wv, _ = keys3(tr['ws'], u)
                tv, _ = keys3(tr['tr'], u)
                col = keysc(tr['col'], np.array([u]))[0]
                wst = max(float(wv) * tr['w'], 0.3)
                q = self.proj(bp)
                if q[2] > 2:
                    px = wst / q[2] * f * (1.6 if tr['tex'] else 1.0)
                    tex = TX[key][k % len(TX[key])]
                    al = (1 - float(tv)) * (1.0 if tr['tex'] else 0.8)
                    items.append((float(q[2]), tex, float(q[0]), float(q[1]), px, px, (k * 73) % 360, al, col * (2.0 * EXPO if tr['le'] > 0.5 else 1.0), tr['le'], None))
                age += max(0.008, 0.33 * wst / vb)
                k += 1
        items.sort(key=lambda r: -r[0])
        for it in items:
            self.blit(buf, zbuf, *it)
        self.nItems = len(items)
        # ---------- 泛光、压到能显示的范围
        hi = np.clip(buf - 1.0, 0, 6)
        b1 = np.stack([blur_f(hi[..., c], max(2, W // 160)) for c in range(3)], axis=-1)
        b2 = np.stack([blur_f(hi[..., c], max(4, W // 28)) for c in range(3)], axis=-1)
        buf = buf + b1 * 0.26 + b2 * 0.28
        mx = buf.max(axis=-1, keepdims=True)
        buf = buf + np.clip(mx - 1.2, 0, 4) * 0.10          # 太亮的往白里走
        knee = 0.72
        over = np.clip(buf - knee, 0, None)
        buf = np.where(buf > knee, knee + (1 - knee) * (1 - np.exp(-over / (1 - knee))), buf)
        out = np.clip(buf, 0, 1) ** (1 / 2.2) * 255
        im = Image.fromarray(out.astype(np.uint8), 'RGB')
        return im.resize((W // SS, H // SS), Image.LANCZOS)

    def blit(self, buf, zbuf, z, tex, cx, cy, w, h, ang, alpha, rgbm, le, quad):
        H, W = buf.shape[:2]
        if quad is not None:
            xs, ys = [q[0] for q in quad], [q[1] for q in quad]
            x0, y0, x1, y1 = int(math.floor(min(xs))), int(math.floor(min(ys))), int(math.ceil(max(xs))), int(math.ceil(max(ys)))
            if x1 - x0 < 2 or y1 - y0 < 2 or x1 - x0 > 6000 or y1 - y0 > 6000:
                return
            n = tex.size[0]
            src = [(0, 0), (n, 0), (n, n), (0, n)]
            dst = [(q[0] - x0, q[1] - y0) for q in quad]
            A, B = [], []
            for (X, Y), (U, V) in zip(dst, src):   # 输出 (X, Y) → 贴图 (U, V)
                A.append([X, Y, 1, 0, 0, 0, -U * X, -U * Y]); B.append(U)
                A.append([0, 0, 0, X, Y, 1, -V * X, -V * Y]); B.append(V)
            try:
                co = np.linalg.solve(np.array(A, float), np.array(B, float))
            except np.linalg.LinAlgError:
                return
            im = tex.transform((x1 - x0, y1 - y0), Image.PERSPECTIVE, tuple(co), Image.BILINEAR)
            cov = 1.0
        else:
            cov = 1.0
            if w < 1.5:
                cov *= max(w, 0.05) / 1.5
                w = 1.5
            if h < 1.5:
                cov *= max(h, 0.05) / 1.5
                h = 1.5
            if w > 5000 or h > 5000:
                return
            if cx + w < -50 or cy + h < -50 or cx - w > W + 50 or cy - h > H + 50:
                return
            im = tex.resize((max(1, int(round(w))), max(1, int(round(h)))), Image.BILINEAR)
            if abs(ang) > 0.5:
                im = im.rotate(-ang, expand=True, resample=Image.BILINEAR)
            x0, y0 = int(round(cx - im.size[0] / 2)), int(round(cy - im.size[1] / 2))
        arr = np.asarray(im, np.float32) / 255
        hh, ww = arr.shape[:2]
        xa, ya, xb, yb = max(0, x0), max(0, y0), min(W, x0 + ww), min(H, y0 + hh)
        if xa >= xb or ya >= yb:
            return
        sub = arr[ya - y0:yb - y0, xa - x0:xb - x0]
        a = sub[..., 3] * (alpha * cov) * (zbuf[ya:yb, xa:xb] > z)
        rgb = sub[..., :3] ** 2.2 * np.asarray(rgbm, np.float32)[None, None, :]
        a3 = a[..., None]
        buf[ya:yb, xa:xb] = buf[ya:yb, xa:xb] * (1 - a3 * (1 - le)) + rgb * a3


def blur_f(a, k):   # 糊开 k 个像素上下（缩小再放大；PIL 的高斯模糊不收浮点图）
    H, W = a.shape
    im = Image.fromarray(np.ascontiguousarray(a, np.float32), 'F')
    im = im.resize((max(1, W // k), max(1, H // k)), Image.BOX).resize((W, H), Image.BICUBIC)
    return np.clip(np.asarray(im, np.float32), 0, None)


def label(img, text, xy, size, col=(255, 255, 255)):
    d = ImageDraw.Draw(img)
    fnt = ImageFont.truetype(FONT, size)
    d.text((xy[0] + 2, xy[1] + 2), text, font=fnt, fill=(0, 0, 0))
    d.text(xy, text, font=fnt, fill=col)


def main():
    D = json.load(open(sys.argv[1], encoding='utf-8'))
    out = sys.argv[2]
    at = [float(x) for x in (arg('at') or ','.join(str(s['t']) for s in D['scenes'])).split(',')]
    W = int(arg('w', '960'))
    H = W * 9 // 16
    cols = int(arg('cols', '3'))
    fov = float(arg('fov', '50'))
    cam = [float(x) for x in arg('cam', '-50,19,-88').split(',')]
    aim = float(arg('aim', '15'))
    cam2 = [float(x) for x in arg('cam2', '-82,36,-146').split(',')]
    aim2 = float(arg('aim2', '34'))
    wide = float(arg('wide', '2.5'))
    TX = make_textures()
    F1, F2 = Frame(D, W, H, fov, cam, aim), Frame(D, W, H, fov, cam2, aim2)
    F1.TX = F2.TX = TX
    ims = []
    for t in at:
        F = F2 if t >= wide else F1
        im = F.render(t)
        label(im, '炸开后 %s 秒' % (('%.2f' % t).rstrip('0').rstrip('.')), (16, 12), max(18, W // 40))
        ims.append(im)
        print('  %.2f 秒：%d 颗' % (t, F.nItems), flush=True)
        if DEBUG:
            for r in sorted(F.dbg, key=lambda r: -r[3])[:int(arg('dbgn', '14'))]:
                print('     ', r)
        if arg('dir'):
            os.makedirs(arg('dir'), exist_ok=True)
            im.save(os.path.join(arg('dir'), 'boom_%05.2f.jpg' % t), quality=92)
    rows = (len(ims) + cols - 1) // cols
    gap, foot = 8, max(44, W // 20)
    sheet = Image.new('RGB', (cols * W + (cols - 1) * gap, rows * H + (rows - 1) * gap + foot), (18, 18, 18))
    for i, im in enumerate(ims):
        sheet.paste(im, ((i % cols) * (W + gap), (i // cols) * (H + gap)))
    label(sheet, '示意图：按游戏里这次殉爆的参数重放画出来的（%s，%d 种发射器、%d 次喷发），不是游戏截图——贴图是仿的，车是零件拼的替身'
          % (D['veh'].upper(), len(D['props']), len(D['events'])), (16, rows * (H + gap) + 6), max(16, W // 46), (232, 232, 232))
    sheet.save(out, quality=92)
    print('写到', out, sheet.size)


if __name__ == '__main__':
    main()
