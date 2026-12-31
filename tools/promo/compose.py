# 全面大战场——宣传图排版（tools/promo/promo_scene.py 渲出来的图 → promo/ 的图标、宣传图）
#   python3 -I tools/promo/compose.py <渲染目录> <输出目录>
#   调色（S 曲线、暗部偏冷、亮部偏暖）、暗角、胶片颗粒；中文字用 Noto Sans CJK；数字都是仓库里真统计出来的（见 STATS）
import json, math, os, random, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

SRC = sys.argv[1] if len(sys.argv) > 1 else "."
DST = sys.argv[2] if len(sys.argv) > 2 else "."
FONTS = "/usr/share/fonts/opentype/noto/"
random.seed(3)

# 仓库里统计的（12-03 重数）：科技树 TechTree.lua 138 台；models/veh + models/air 103 个 GLB 原模型；src 下脚本 144132 行
STATS = {"tree": 138, "models": 103, "lines_wan": 14.4, "nations": 5}


def font(weight, size):
    path = {"black": "NotoSansCJK-Black.ttc", "bold": "NotoSansCJK-Bold.ttc", "medium": "NotoSansCJK-Medium.ttc",
            "regular": "NotoSansCJK-Regular.ttc", "light": "NotoSansCJK-Light.ttc"}[weight]
    p = os.path.join(FONTS, path)
    if not os.path.exists(p):
        p = os.path.join(FONTS, "NotoSansCJK-Regular.ttc")
    if not os.path.exists(p):   # 没装 Noto 的机器：文泉驿正黑（只有一种粗细，粗体靠描边加粗）
        f = ImageFont.truetype("/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc", size, index=0)
        f.fake_bold = {"black": 0.035, "bold": 0.025, "medium": 0.012}.get(weight, 0)
        return f
    for i in range(10):   # .ttc 里挑简体中文（SC）那一个字形
        try:
            f = ImageFont.truetype(p, size, index=i)
        except Exception:
            break
        if "SC" in " ".join(f.getname()):
            return f
    return ImageFont.truetype(p, size)


def load(name):
    im = Image.open(os.path.join(SRC, name))
    a = np.asarray(im).astype(np.float32)
    mx = 65535.0 if a.max() > 255 else 255.0
    a = a / mx
    return a   # H × W × (3|4)，0～1


def grade(rgb, contrast=1.18, shadow=(-0.006, 0.010, 0.026), high=(0.035, 0.012, -0.02), sat=0.92, vig=0.42, grain=0.018, lift=0.0):
    x = np.clip(rgb[..., :3], 0, 1)
    l = (0.2126 * x[..., 0] + 0.7152 * x[..., 1] + 0.0722 * x[..., 2])[..., None]
    # S 曲线（围绕 0.45）
    x = np.clip(0.45 + (x - 0.45) * contrast, 0, 1)
    x = x * x * (3 - 2 * x) * 0.35 + x * 0.65
    # 暗部偏冷、亮部偏暖
    x = x + (1 - l) ** 2 * np.array(shadow) + l ** 2 * np.array(high)
    # 饱和度
    g = (0.2126 * x[..., 0] + 0.7152 * x[..., 1] + 0.0722 * x[..., 2])[..., None]
    x = g + (x - g) * sat
    x = x * (1 - lift) + lift
    h, w = x.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w]
    r = np.sqrt(((xx - w / 2) / (w / 2)) ** 2 + ((yy - h / 2) / (h / 2)) ** 2) / math.sqrt(2)
    x = x * (1 - vig * np.clip(r - 0.25, 0, 1) ** 1.6)[..., None]
    if grain > 0:
        n = np.random.default_rng(5).normal(0, grain, (h, w, 1)).astype(np.float32)
        x = x + n * (1 - 0.6 * g)
    return np.clip(x, 0, 1)


def to_img(x):
    return Image.fromarray((np.clip(x, 0, 1) * 255 + 0.5).astype(np.uint8))


def sharpen(im, r=1.2, p=60):
    return im.filter(ImageFilter.UnsharpMask(radius=r, percent=p, threshold=2))


def text_w(f, s, track=0):
    return sum(f.getlength(ch) for ch in s) + track * (len(s) - 1)


def draw_text(im, xy, s, f, fill=(255, 255, 255), track=0, shadow=(0, 0, 0), shadow_r=10, shadow_a=170, anchor="ls", glow=None):
    # 先画一层模糊的黑影（压在画面上读得清），再画字；track：字距（像素）
    x0, y0 = xy
    W = text_w(f, s, track)
    if anchor[0] == "m":
        x0 -= W / 2
    elif anchor[0] == "r":
        x0 -= W
    layer = Image.new("RGBA", im.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    x = x0
    for ch in s:
        d.text((x, y0), ch, font=f, fill=(*shadow, 255), anchor="l" + anchor[1])
        x += f.getlength(ch) + track
    a = layer.split()[3].filter(ImageFilter.GaussianBlur(shadow_r)).point(lambda v: min(255, int(v * shadow_a / 255)))
    sh = Image.new("RGBA", im.size, (*shadow, 0))
    sh.putalpha(a)
    im.alpha_composite(sh)
    if glow:
        gl = Image.new("RGBA", im.size, (0, 0, 0, 0))
        d2 = ImageDraw.Draw(gl)
        x = x0
        for ch in s:
            d2.text((x, y0), ch, font=f, fill=(*glow, 255), anchor="l" + anchor[1])
            x += f.getlength(ch) + track
        ga = gl.split()[3].filter(ImageFilter.GaussianBlur(14)).point(lambda v: int(v * 0.55))
        g2 = Image.new("RGBA", im.size, (*glow, 0))
        g2.putalpha(ga)
        im.alpha_composite(g2)
    d = ImageDraw.Draw(im)
    x = x0
    sw = int(round(getattr(f, "fake_bold", 0) * f.size))
    for ch in s:
        d.text((x, y0), ch, font=f, fill=fill, anchor="l" + anchor[1], stroke_width=sw, stroke_fill=fill)
        x += f.getlength(ch) + track
    return W


def title_block(im, x, y, scale=1.0, sub=None, sub_size=None, align="l"):
    # 「全面大战场」：粗黑体、宽字距、白字带一点暖；左边一道红竖条；下面一行小字
    f = font("black", int(132 * scale))
    tw = text_w(f, "全面大战场", int(10 * scale))
    x0 = x if align == "l" else x - tw / 2
    d = ImageDraw.Draw(im)
    d.rectangle([x0 - int(26 * scale), y - int(118 * scale), x0 - int(14 * scale), y + int(8 * scale)], fill=(214, 38, 32, 255))
    draw_text(im, (x0, y), "全面大战场", f, fill=(246, 242, 236), track=int(10 * scale), shadow_r=int(16 * scale), shadow_a=200)
    if sub:
        fs = font("medium", sub_size or int(38 * scale))
        draw_text(im, (x0 + 2, y + int(62 * scale)), sub, fs, fill=(222, 226, 232), track=int(6 * scale), shadow_r=8, shadow_a=200)
    return tw


def stat_bar(im, items, y, x0=None, gap=54, num_size=76, label_size=26):
    # 底部一排大数字 + 小字说明，中间细竖线隔开
    fN, fL = font("black", num_size), font("regular", label_size)
    widths = [max(text_w(fN, n, 2), text_w(fL, lab, 3)) for n, lab in items]
    total = sum(widths) + gap * 2 * (len(items) - 1)
    x = x0 if x0 is not None else (im.size[0] - total) / 2
    d = ImageDraw.Draw(im)
    for i, ((n, lab), w) in enumerate(zip(items, widths)):
        draw_text(im, (x, y), n, fN, fill=(255, 255, 255), track=2, shadow_r=10, shadow_a=200)
        draw_text(im, (x + 2, y + int(label_size * 1.5)), lab, fL, fill=(206, 212, 220), track=3, shadow_r=6, shadow_a=200)
        x += w
        if i < len(items) - 1:
            x += gap
            d.line([(x, y - num_size * 0.75), (x, y + label_size * 1.4)], fill=(255, 255, 255, 110), width=2)
            x += gap


def blueprint_bg(w, h, top=(10, 16, 26), bottom=(4, 7, 12)):
    yy = np.linspace(0, 1, h)[:, None, None]
    bg = np.array(top)[None, None, :] * (1 - yy) + np.array(bottom)[None, None, :] * yy
    bg = np.repeat(bg, w, axis=1).astype(np.float32) / 255.0
    im = to_img(bg).convert("RGBA")
    d = ImageDraw.Draw(im)
    step = max(24, w // 64)
    for x in range(0, w, step):
        d.line([(x, 0), (x, h)], fill=(70, 140, 190, 22 if x % (step * 4) else 46), width=1)
    for y in range(0, h, step):
        d.line([(0, y), (w, y)], fill=(70, 140, 190, 22 if y % (step * 4) else 46), width=1)
    return im


def over_bg(render_rgba, bg):
    fg = to_img(render_rgba[..., :3]).convert("RGBA")
    a = (np.clip(render_rgba[..., 3], 0, 1) * 255).astype(np.uint8) if render_rgba.shape[2] == 4 else None
    if a is not None:
        fg.putalpha(Image.fromarray(a))
    out = bg.copy()
    # 发光的线和面：先加一层模糊的光晕（屏幕叠加），再把本体叠上去
    glow = fg.filter(ImageFilter.GaussianBlur(max(2, bg.size[0] // 300)))
    out = Image.alpha_composite(out, Image.blend(Image.new("RGBA", out.size, (0, 0, 0, 0)), glow, 0.9))
    out = Image.alpha_composite(out, fg)
    return out


def callout(im, p, label_xy, title, body, col=(120, 220, 255), side="r"):
    # 从画面上的点 p 拉一根折线到 label_xy，旁边写标题（粗）和说明（细）
    d = ImageDraw.Draw(im)
    W, H = im.size
    px, py = p[0] * W, p[1] * H
    lx, ly = label_xy
    elbow = (lx - 30, ly) if side == "r" else (lx + 30, ly)
    d.line([(px, py), elbow, (lx, ly)], fill=(*col, 230), width=2)
    d.ellipse([px - 6, py - 6, px + 6, py + 6], outline=(*col, 255), width=2)
    d.ellipse([px - 2, py - 2, px + 2, py + 2], fill=(*col, 255))
    ft, fb = font("bold", 30), font("regular", 24)
    tx = lx + (10 if side == "r" else -10)
    anchor = "ls" if side == "r" else "rs"
    draw_text(im, (tx, ly - 6), title, ft, fill=(240, 246, 250), track=2, shadow_r=6, shadow_a=220, anchor=anchor)
    draw_text(im, (tx, ly + 28), body, fb, fill=(*col,), track=1, shadow_r=6, shadow_a=220, anchor=anchor)


# ---------------------------------------------------------------- 各张图
def make_hero():
    x = load("hero_final.png")
    g = grade(x)
    im = sharpen(to_img(g)).convert("RGBA")
    W, H = im.size
    # 左上角压暗一点，好放字
    sh = Image.new("RGBA", im.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(sh)
    for i in range(60):
        a = int(150 * (1 - i / 60) ** 2)
        d.rectangle([0, 0, int(W * (0.62 - i * 0.004)), int(H * (0.42 - i * 0.004))], fill=(4, 6, 10, 0))
    shade = np.zeros((H, W), np.float32)
    yy, xx = np.mgrid[0:H, 0:W]
    shade = np.clip(1 - np.sqrt((xx / (W * 0.62)) ** 2 + (yy / (H * 0.5)) ** 2), 0, 1) ** 1.4 * 0.55
    dark = Image.new("RGBA", im.size, (4, 6, 10, 0))
    dark.putalpha(Image.fromarray((shade * 255).astype(np.uint8)))
    im = Image.alpha_composite(im, dark)
    title_block(im, 96, 210, 1.0, sub="坦克 · 战机 · 直升机　同一片雪山战场")
    stat_bar(im, [(str(STATS["tree"]), "台科技树载具"), ("%d+" % (STATS["models"] // 10 * 10), "个真实 3D 模型"),
                  ("逐发", "弹道与穿深计算"), ("%.1f万" % STATS["lines_wan"], "行游戏脚本")], H - 92, x0=96, gap=42, num_size=64, label_size=24)
    im.convert("RGB").save(os.path.join(DST, "宣传图_1.png"), optimize=True)


def make_xray():
    x = load("xray_final.png")
    pts = json.load(open(os.path.join(SRC, "xray_final.json"), encoding="utf-8"))
    H, W = x.shape[:2]
    bg = blueprint_bg(W, H)
    im = over_bg(x, bg)
    c = (120, 220, 255)
    CA = {"ammo": (236, 62, 196), "engine": (46, 156, 255), "crew": (170, 200, 146), "fuel": (150, 170, 120), "optics": (96, 200, 210)}
    # 左边一列（字右对齐、引线往右拉到车上）、右边一列（字左对齐、引线往左拉）；都放在车身外面的空白里
    LX, RX = int(W * 0.30), int(W * 0.80)
    callout(im, pts["tur_front"][:2], (LX, int(H * 0.40)), "炮塔正面", "等效 750 mm（穿甲）/ 1300 mm（破甲）", c, side="l")
    callout(im, pts["hull_front"][:2], (LX, int(H * 0.56)), "车体正面", "等效 600 mm / 1000 mm", c, side="l")
    callout(im, pts["muzzle"][:2], (int(W * 0.235), int(H * 0.86)), "125 mm 滑膛炮 · 3BM60", "贫铀穿甲弹  初速 1660 m/s  穿深 720 mm", c, side="r")
    callout(im, pts["sight"][:2], (RX, int(H * 0.24)), "「松树-U」炮长镜", "昼光 4/12×  热像 3.7/12×", CA["optics"], side="r")
    callout(im, pts["engine"][:2], (RX + 40, int(H * 0.41)), "发动机舱", "打坏了动不了、会起火", CA["engine"], side="r")
    callout(im, pts["gnr"][:2], (RX - 10, int(H * 0.585)), "三人车组", "驾驶员 · 炮长 · 车长 逐个结算", CA["crew"], side="r")
    callout(im, pts["carousel"][:2], (RX - 30, int(H * 0.86)), "转盘式自动装弹机", "被打穿就殉爆，炮塔整个掀飞", CA["ammo"], side="r")
    # 左上标题
    f = font("black", 92)
    draw_text(im, (96, 150), "拆到每一个零件", f, fill=(240, 246, 250), track=8, shadow_r=12, shadow_a=200)
    fs = font("regular", 32)
    draw_text(im, (100, 206), "X 光透视 · 模块化伤害：装甲按等效厚度，乘员、弹药、发动机逐个结算", fs, fill=(150, 210, 240), track=3)
    ff = font("light", 22)
    draw_text(im, (100, H - 40), "T-90M · 数据取自游戏内伤害模型（WtDamage）与弹道表（Ballistics）", ff, fill=(110, 150, 180), track=2, shadow_a=0)
    im.convert("RGB").save(os.path.join(DST, "宣传图_2.png"), optimize=True)


def make_icon():
    real = load("icon_real.png")
    xr = load("icon_xray.png")
    H, W = real.shape[:2]
    g = grade(real, vig=0.5)
    a = to_img(g).convert("RGBA")
    bg = blueprint_bg(W, H)
    b = over_bg(xr, bg)
    # 斜切：右上 → 左下偏右，右边是 X 光
    yy, xx = np.mgrid[0:H, 0:W]
    edge = (xx - W * 0.58) + (yy - H * 0.5) * 0.42
    m = np.clip(edge / 2.0 + 0.5, 0, 1)
    mask = Image.fromarray((m * 255).astype(np.uint8))
    im = Image.composite(b, a, mask)
    # 切口一道发光的线
    line = np.exp(-(edge / (W * 0.004)) ** 2)
    gl = Image.new("RGBA", im.size, (140, 230, 255, 0))
    gl.putalpha(Image.fromarray((np.clip(line, 0, 1) * 235).astype(np.uint8)))
    im = Image.alpha_composite(im, gl)
    glow = gl.filter(ImageFilter.GaussianBlur(W * 0.012))
    im = Image.alpha_composite(im, glow)
    # 下面压暗、写名字
    dark = np.clip((yy / H - 0.62) / 0.38, 0, 1) ** 1.3 * 0.85
    dk = Image.new("RGBA", im.size, (3, 5, 8, 0))
    dk.putalpha(Image.fromarray((dark * 255).astype(np.uint8)))
    im = Image.alpha_composite(im, dk)
    s = W / 512.0
    f = font("black", int(84 * s))
    tw = text_w(f, "全面大战场", int(6 * s))
    x0 = (W - tw) / 2
    draw_text(im, (x0, H - int(52 * s)), "全面大战场", f, fill=(248, 244, 238), track=int(6 * s), shadow_r=int(10 * s), shadow_a=230)
    d = ImageDraw.Draw(im)
    d.rectangle([x0, H - int(40 * s), x0 + tw, H - int(34 * s)], fill=(214, 38, 32, 255))
    out = im.convert("RGB").resize((512, 512), Image.LANCZOS)
    out.save(os.path.join(DST, "图标_512.png"), optimize=True)


def xray_side_bg(g, W, H):
    # X 光那半边的底：写实那张去色、压到很暗、染成深蓝（山、烟的轮廓还隐约看得见，跟左边连得上），再铺蓝图网格
    l = (0.2126 * g[..., 0] + 0.7152 * g[..., 1] + 0.0722 * g[..., 2])[..., None]
    base = np.array([5, 10, 18], np.float32) / 255.0
    tint = np.array([0.30, 0.55, 0.80], np.float32)
    x = base + (l ** 1.3) * 0.26 * tint
    im = to_img(x).convert("RGBA")
    d = ImageDraw.Draw(im)
    step = max(24, W // 64)
    for xg in range(0, W, step):
        d.line([(xg, 0), (xg, H)], fill=(80, 150, 200, 20 if xg % (step * 4) else 44), width=1)
    for yg in range(0, H, step):
        d.line([(0, yg), (W, yg)], fill=(80, 150, 200, 20 if yg % (step * 4) else 44), width=1)
    return im


def make_cover():
    # 封面：左边写实（黄昏雪原、T-90M 开炮），右边同一辆车被「扫描」成 X 光：发光的外壳线 + 乘员、弹药、发动机这些模块
    real = load("cover_real.png")
    xr = load("cover_xray.png")
    pts = json.load(open(os.path.join(SRC, "cover_real.json"), encoding="utf-8"))
    H, W = real.shape[:2]
    s = W / 1920.0
    g = grade(real, contrast=1.14, vig=0.36, grain=0.014)
    a = sharpen(to_img(g)).convert("RGBA")
    b = over_bg(xr, xray_side_bg(g, W, H))
    # 扫描线：过炮塔中间，上头往右斜 14°；右边是 X 光
    sx, sy = pts["tur_c"][0] * W, pts["tur_c"][1] * H
    t = math.tan(math.radians(14))
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    edge = xx - (sx + (sy - yy) * t)
    m = np.clip(edge / 1.5 + 0.5, 0, 1)
    im = Image.composite(b, a, Image.fromarray((m * 255).astype(np.uint8)))
    # X 光那边靠扫描线一侧：一层淡青色的光往右散开（刚扫过去的样子）
    haze = np.clip(1 - edge / (W * 0.16), 0, 1) ** 2.2 * (edge > 0) * 0.30
    hz = Image.new("RGBA", im.size, (90, 200, 255, 0))
    hz.putalpha(Image.fromarray((haze * 255).astype(np.uint8)))
    im = Image.alpha_composite(im, hz)
    # 扫描线本身：亮芯 + 光晕
    line = np.exp(-(edge / (2.2 * s)) ** 2)
    gl = Image.new("RGBA", im.size, (170, 238, 255, 0))
    gl.putalpha(Image.fromarray((np.clip(line, 0, 1) * 255).astype(np.uint8)))
    glow = gl.filter(ImageFilter.GaussianBlur(10 * s))
    im = Image.alpha_composite(im, glow)
    im = Image.alpha_composite(im, glow)
    im = Image.alpha_composite(im, gl)
    # 扫描线上的刻度（每 40 像素一小格，每 5 格一长格）
    d = ImageDraw.Draw(im)
    for k, yk in enumerate(range(0, H, int(40 * s))):
        xk = sx + (sy - yk) * t
        L = (16 if k % 5 == 0 else 7) * s
        d.line([(xk + 3 * s, yk), (xk + 3 * s + L, yk)], fill=(170, 238, 255, 200), width=max(1, int(2 * s)))
    # X 光那边的标注（3 个就够：封面不堆字）
    CA = {"ammo": (236, 62, 196), "engine": (46, 156, 255), "crew": (170, 200, 146)}
    RX = int(W * 0.835)
    callout(im, pts["carousel"][:2], (RX, int(H * 0.80)), "转盘式自动装弹机", "被打穿就殉爆", CA["ammo"], side="r")
    callout(im, pts["engine"][:2], (RX + int(20 * s), int(H * 0.46)), "发动机舱", "打坏了趴窝、起火", CA["engine"], side="r")
    callout(im, pts["cmd"][:2], (RX - int(40 * s), int(H * 0.27)), "车长 · 炮长", "乘员逐个结算", CA["crew"], side="r")
    # 下面压暗：放数字
    dark = np.clip((yy / H - 0.70) / 0.30, 0, 1) ** 1.4 * 0.82
    dk = Image.new("RGBA", im.size, (3, 5, 8, 0))
    dk.putalpha(Image.fromarray((dark * 255).astype(np.uint8)))
    im = Image.alpha_composite(im, dk)
    # 左上：标题（左上角稍压暗）
    sh = np.clip(1 - np.sqrt((xx / (W * 0.55)) ** 2 + (yy / (H * 0.46)) ** 2), 0, 1) ** 1.5 * 0.5
    shd = Image.new("RGBA", im.size, (4, 6, 10, 0))
    shd.putalpha(Image.fromarray((sh * 255).astype(np.uint8)))
    im = Image.alpha_composite(im, shd)
    title_block(im, int(96 * s), int(206 * s), 1.0 * s, sub="真实建模 · 逐发弹道 · 模块化伤害", sub_size=int(36 * s))
    stat_bar(im, [(str(STATS["tree"]), "台科技树载具"), ("%d+" % (STATS["models"] // 10 * 10), "个真实 3D 模型"),
                  ("5", "国科技树"), ("%.1f万" % STATS["lines_wan"], "行游戏脚本")], H - int(80 * s), x0=int(96 * s), gap=int(40 * s),
             num_size=int(62 * s), label_size=int(23 * s))
    im.convert("RGB").save(os.path.join(DST, "宣传图_1.png"), optimize=True)


def make_desert():
    # 12-03 用户发了一张游戏截图（夕阳沙漠：99A 开炮、头顶歼-20、远处直-10、爆炸黑烟柱）「设计一张这样的宣传图」：
    #   tools/promo/promo_scene.py 的 desert 镜头（游戏里的真模型）渲出来 → 暖色调色、左上压暗放标题、底下压暗放数字
    x = load("desert_final.png")
    g = grade(x, contrast=1.14, shadow=(0.004, 0.0, -0.012), high=(0.03, 0.012, -0.022), sat=1.0, vig=0.48, grain=0.014)
    im = sharpen(to_img(g)).convert("RGBA")
    W, H = im.size
    yy, xx = np.mgrid[0:H, 0:W]
    shade = np.clip(1 - np.sqrt((xx / (W * 0.55)) ** 2 + (yy / (H * 0.42)) ** 2), 0, 1) ** 1.5 * 0.5   # 左上
    shade = np.maximum(shade, np.clip((yy / H - 0.72) / 0.28, 0, 1) ** 1.6 * 0.62)                    # 底边
    dark = Image.new("RGBA", im.size, (10, 6, 4, 0))
    dark.putalpha(Image.fromarray((shade * 255).astype(np.uint8)))
    im = Image.alpha_composite(im, dark)
    k = W / 1920
    title_block(im, int(96 * k), int(200 * k), k, sub="坦克 · 战机 · 直升机　同一片沙漠战场")
    stat_bar(im, [(str(STATS["tree"]), "台科技树载具"), ("%d+" % (STATS["models"] // 10 * 10), "个真实 3D 模型"),
                  ("逐发", "弹道与穿深计算"), ("%.1f万" % STATS["lines_wan"], "行游戏脚本")], H - int(80 * k), x0=int(96 * k),
             gap=int(42 * k), num_size=int(62 * k), label_size=int(24 * k))
    im.convert("RGB").save(os.path.join(DST, "宣传图_沙漠.png"), optimize=True)


def make_desert_clean():
    # 12-03 用户「把文字去掉」：同一张图只调色、暗角，不压暗角落、不放字
    x = load("desert_final.png")
    g = grade(x, contrast=1.14, shadow=(0.004, 0.0, -0.012), high=(0.03, 0.012, -0.022), sat=1.0, vig=0.42, grain=0.014)
    sharpen(to_img(g)).save(os.path.join(DST, "宣传图_沙漠_无字.png"), optimize=True)


if __name__ == "__main__":
    which = sys.argv[3:] or ["cover", "xray", "icon"]
    os.makedirs(DST, exist_ok=True)
    for w in which:
        {"hero": make_hero, "cover": make_cover, "xray": make_xray, "icon": make_icon, "desert": make_desert, "desert_clean": make_desert_clean}[w]()
        print("排好了", w)
