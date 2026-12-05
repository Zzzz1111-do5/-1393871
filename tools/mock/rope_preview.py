# 用法：python3 -I tools/mock/rope_preview.py tools/mock/rope_preview.json <输出.jpg> [med] [near,side,far]
#   rope_preview.json 是照 Client/MslSmoke.lua 的 ROPE.med 手抄的（改了那张表要跟着改这里；还没做成自动导出）
# 导弹烟迹示意图（第二版）：按 ROPE 的规格画——body 不带贴图的几层带子一层套一层（沿弹道连续），lumps 带烟团贴图的毛边
#   规格的写法和 MslSmoke.lua 的 ROPE 表一一对应（单位：格，1 米 = 2.8 格；时间是占这一层寿命的几成）
import math, sys, json
import numpy as np
from PIL import Image, ImageDraw, ImageFont

FONT = '/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc'
M = 2.8
SSAA = 2

def keys(k, t):
    return float(np.interp(t, k[0::2], k[1::2]))

def stamp_smoke(n=64, seed=0):
    r0 = np.random.RandomState(seed)
    y, x = np.mgrid[0:n, 0:n]
    u, v = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    a = np.zeros((n, n))
    for _ in range(9):
        cx, cy, rr = r0.uniform(-0.45, 0.45), r0.uniform(-0.45, 0.45), r0.uniform(0.3, 0.55)
        a = np.maximum(a, np.clip(1 - np.hypot(u - cx, v - cy) / rr, 0, 1) ** 0.8)
    a *= np.clip(1.15 - np.hypot(u, v), 0, 1)
    return a * 0.33   # 自带的烟贴图最多三成不透明
SMOKES = [stamp_smoke(seed=i) for i in range(8)]

def glow(n=64):
    y, x = np.mgrid[0:n, 0:n]
    r = np.hypot((x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1)
    return np.clip(1 - r, 0, 1) ** 1.3
GLOW = glow()

def sky(W, H):
    top, hor = np.array([92, 146, 214.0]), np.array([186, 208, 234.0])
    t = (np.linspace(0, 1, H) ** 0.8)[:, None, None]
    return np.repeat(top[None, None, :] * (1 - t) + hor[None, None, :] * t, W, axis=1)

class Canvas:
    def __init__(self, W, H):
        self.W, self.H = W * SSAA, H * SSAA
        self.rgb = sky(self.W, self.H)
    def over(self, alpha, col):   # alpha：整幅的不透明度图（0～1）
        a = alpha[:, :, None]
        self.rgb = self.rgb * (1 - a) + np.array(col, float)[None, None, :] * a
    def over_rgb(self, alpha, rgbimg):
        a = alpha[:, :, None]
        self.rgb = self.rgb * (1 - a) + rgbimg * a
    def stamp(self, st, cx, cy, lw, lh, ang, alpha, col):
        if alpha <= 0.004 or lw < 0.25 or lh < 0.25: return
        cov = 1.0
        if lh < 1: cov *= lh; lh = 1.0
        if lw < 1: lw = 1.0
        im = Image.fromarray((st * 255).astype(np.uint8)).resize((max(1, int(round(lw))), max(1, int(round(lh)))), Image.BILINEAR)
        if abs(ang) > 0.02: im = im.rotate(-math.degrees(ang), expand=True, resample=Image.BILINEAR)
        a = np.asarray(im).astype(float) / 255 * alpha * cov
        h, w = a.shape
        x0, y0 = int(round(cx - w / 2)), int(round(cy - h / 2))
        xa, ya, xb, yb = max(0, x0), max(0, y0), min(self.W, x0 + w), min(self.H, y0 + h)
        if xa >= xb or ya >= yb: return
        sub = a[ya - y0:yb - y0, xa - x0:xb - x0][:, :, None]
        self.rgb[ya:yb, xa:xb] = self.rgb[ya:yb, xa:xb] * (1 - sub) + np.array(col, float)[None, None, :] * sub
    def image(self):
        im = Image.fromarray(np.clip(self.rgb, 0, 255).astype(np.uint8))
        return im.resize((self.W // SSAA, self.H // SSAA), Image.LANCZOS)

class View:
    def __init__(self, C, cam, look, fov):
        self.C = C
        self.cam = np.array(cam, float)
        f = np.array(look, float) - self.cam; f /= np.linalg.norm(f)
        r = np.cross(f, [0, 1, 0]); r /= np.linalg.norm(r)
        u = np.cross(r, f)
        self.f, self.r, self.u = f, r, u
        self.fl = C.W / (2 * math.tan(math.radians(fov / 2)))
    def proj(self, P):
        d = P - self.cam
        z = float(d @ self.f)
        if z < 2: return None
        return self.C.W / 2 + self.fl * float(d @ self.r) / z, self.C.H / 2 - self.fl * float(d @ self.u) / z, z

def band(V, path, head_s, speed, life, wkeys, akeys, col0, col1, wk=1.0, step=1.5):
    # 不带贴图的带子：沿弹道一段段四边形，宽、不透明度按烟龄；返回整幅的不透明度图和颜色图
    C = V.C
    alpha = Image.new('F', (C.W, C.H), 0.0)
    d = ImageDraw.Draw(alpha)
    colimg = None
    prev = None
    s = max(0.0, head_s - life * speed)
    while s <= head_s:
        age = (head_s - s) / speed
        t = min(1.0, age / life)
        pr = V.proj(path(s))
        pr2 = V.proj(path(min(head_s, s + 0.5)))
        if pr and pr2:
            x, y, z = pr
            dx, dy = pr2[0] - x, pr2[1] - y
            n = math.hypot(dx, dy) or 1.0
            nx, ny = -dy / n, dx / n
            w_px = keys(wkeys, t) * wk / M * V.fl / z
            a = keys(akeys, t)
            if w_px < 1.0: a *= w_px; w_px = 1.0
            hw = w_px / 2
            cur = ((x + nx * hw, y + ny * hw), (x - nx * hw, y - ny * hw), a)
            if prev: d.polygon([prev[0], cur[0], cur[1], prev[1]], fill=(prev[2] + a) / 2)
            prev = cur
        else:
            prev = None
        s += step
    return np.asarray(alpha)

def lumps(V, path, head_s, speed, life, wkeys, trkeys, tl, col, seed, wk=1.0):
    C = V.C
    tl_m = tl * wk / M
    rs = np.random.RandomState(seed)
    s = max(0.0, head_s - life * speed) + rs.uniform(0, tl_m)
    k = 0
    while s < head_s:
        age = (head_s - s) / speed
        t = age / life
        if t < 1:
            pr, pr2 = V.proj(path(s)), V.proj(path(s + 1.0))
            if pr and pr2:
                x, y, z = pr
                ppm = math.hypot(pr2[0] - x, pr2[1] - y)
                ang = math.atan2(pr2[1] - y, pr2[0] - x)
                C.stamp(SMOKES[(k + seed) % len(SMOKES)], x, y, tl_m * ppm, keys(wkeys, t) * wk / M * V.fl / z, ang, 1 - keys(trkeys, t), col)
        s += tl_m; k += 1

def draw_rope(V, path, head_s, speed, spec, lifeK=1.0):
    wk = spec.get('k', 1.0)
    B = spec['body']
    life = min(20, B['life'] * lifeK)
    for nest in B['nest']:
        wkeys = [v * (nest if i % 2 else 1) for i, v in enumerate(B['w'])]
        a = band(V, path, head_s, speed, life, wkeys, B['a'], B['c0'], B['c1'], wk)
        V.C.over(a, B['c0'])
    for i, L in enumerate(spec.get('lumps', [])):
        lumps(V, path, head_s, speed, min(20, L['life'] * lifeK), L['w'], L['tr'], L['tl'], L['c'], 3 + i * 5, wk)

def draw_old(V, path, head_s, speed):
    # 第四十五包：远处那条细线（等宽）+ 离镜头三百多米以内的粒子烟团
    a = band(V, path, head_s, speed, 8.0, [0, 0.96, 0.22, 1.6, 1, 1.6], [0, 0.30, 0.6, 0.15, 1, 0], None, None)
    V.C.over(a, (226, 226, 222))
    rs = np.random.RandomState(5)
    gap = max(4.5 / M, speed / 330.0)
    s = rs.uniform(0, gap); k = 0
    while s < head_s:
        age = (head_s - s) / speed
        t = age / 7.5
        p = path(s)
        dist = float(np.linalg.norm(p - V.cam))
        if t < 1 and dist < 380:
            pr = V.proj(p)
            if pr:
                x, y, z = pr
                size = keys([0, 5, 0.04, 9, 0.3, 13, 1, 28], t) / M * V.fl / z
                tr = keys([0, 0.45, 0.5, 0.7, 1, 1], t)
                V.C.stamp(SMOKES[k % len(SMOKES)], x, y, size, size, 0, (1 - tr) * min(1.0, (380 - dist) / 60), (244, 244, 240))
        s += gap; k += 1

def missile_dot(V, p):
    pr = V.proj(p)
    if not pr: return
    x, y, z = pr
    r = max(1.5 * SSAA, 0.5 * V.fl / z)
    V.C.stamp(GLOW, x, y, r * 7, r * 7, 0, 0.9, (255, 190, 110))
    V.C.stamp(GLOW, x, y, r * 3, r * 3, 0, 1.0, (255, 246, 226))

def label(img, text, xy, size=28, col=(255, 255, 255)):
    d = ImageDraw.Draw(img)
    fnt = ImageFont.truetype(FONT, size)
    d.text((xy[0] + 2, xy[1] + 2), text, font=fnt, fill=(0, 0, 0))
    d.text(xy, text, font=fnt, fill=col)

def straight(start, dirv):
    start = np.array(start, float); dirv = np.array(dirv, float); dirv /= np.linalg.norm(dirv)
    return lambda s: start + dirv * s

SCENES = {
    # 名字：(镜头, 看向, 视场, 弹道起点, 方向, 速度 米/秒, 飞了几秒, 说明)
    'near': ((0, 0, 0), (40, 12, 100), 62, (-55, -16, 70), (0.42, 0.115, 0.9), 700.0, 5.0, '近处：从发射点侧后方看，弹飞出去 5 秒'),
    'side': ((0, 0, 0), (0, 30, 100), 50, (-900, 40, 420), (1.0, 0.03, 0.0), 650.0, 2.6, '四百米外从侧面看，弹飞了 2.6 秒'),
    'far': ((0, 0, 0), (0, -5, 100), 70, (-3600, -420, 3000), (1.0, 0.11, 0.0), 520.0, 12.0, '远处：3 公里外从侧面看，弹飞了 12 秒'),
}

def render(mode, scene, spec, W=1200, H=675, lifeK=1.0):
    cam, look, fov, start, dirv, speed, T, cap = SCENES[scene]
    C = Canvas(W, H)
    V = View(C, cam, look, fov)
    path = straight(start, dirv)
    head = speed * T
    if mode == 'old': draw_old(V, path, head, speed)
    else: draw_rope(V, path, head, speed, spec, lifeK)
    missile_dot(V, path(head))
    return C.image(), cap

if __name__ == '__main__':
    spec = json.load(open(sys.argv[1], encoding='utf-8'))
    out = sys.argv[2]
    cls = sys.argv[3] if len(sys.argv) > 3 else 'med'
    scenes = sys.argv[4].split(',') if len(sys.argv) > 4 else ['near', 'side', 'far']
    W, H = 1200, 675
    rows = []
    for sc in scenes:
        a, cap = render('old', sc, None, W, H)
        b, _ = render('new', sc, spec[cls], W, H)
        label(a, '以前（第四十五包）', (24, 18)); label(b, '改过以后', (24, 18))
        label(a, cap, (24, H - 50), 24); label(b, cap, (24, H - 50), 24)
        row = Image.new('RGB', (W * 2 + 12, H), (20, 20, 20)); row.paste(a, (0, 0)); row.paste(b, (W + 12, 0))
        rows.append(row)
    foot = 64
    full = Image.new('RGB', (rows[0].width, (H + 12) * len(rows) + foot), (20, 20, 20))
    for i, r in enumerate(rows): full.paste(r, (0, i * (H + 12)))
    label(full, '示意图：按导弹烟迹的参数画的（一般的发动机，如 R-73 / R-27），不是游戏截图——这边没有 Roblox 的渲染器，游戏里的样子以你看到的为准',
          (24, (H + 12) * len(rows) + 14), 26, (235, 235, 235))
    full.save(out, quality=92)
    print(out, full.size)
