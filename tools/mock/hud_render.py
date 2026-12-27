# 把 tools/mock/hudshot.lua 写出的界面元素（JSON）画成 1280×720 的图，看开车时屏幕上到底有什么、叠没叠
#   python3 -I tools/mock/hud_render.py <hud.json> <输出.png> [背景图] [size=1920x1080]（hudshot 用 vp=1920x1080 排的版）
#   WH=1280x640（环境变量）：画面不是 1280 × 720 时（手机横屏的截图，uidump 按镜头的 ViewportSize 排的）；和 size= 一样，给了 WH 以它为准
#   近似：方框（转角度）、圆角、描边、透明度渐变（UIGradient）、裁剪（ClipsDescendants、CanvasGroup 的圆角）、
#   CanvasGroup 的整体透明、字（文泉驿正黑，不转角度）；图片只画个框（写实车图 PicName、弹种图 AmmoPic、HudIcons 的图标照游戏的解法还原）
import json, math, sys
from PIL import Image, ImageDraw, ImageFont, ImageChops

FONT = '/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc'
W, H = 1280, 720
_fonts = {}


def font(sz):
    k = max(6, int(round(sz)))
    if k not in _fonts:
        _fonts[k] = ImageFont.truetype(FONT, k)
    return _fonts[k]


# 照 Roblox 的字体挑字（uidump 记了 Font）：英文、数字用相近的字体（Builder Sans → Inter，RobotoMono → JetBrains Mono，RobotoCondensed → Inter 横着压到 0.86），
#   中文一律退到文泉驿（同游戏：Roboto 系没有中文字形）；粗体的中文描一圈（stroke）模拟粗一档。没记字体的老 JSON 照原来的画法（全用文泉驿 + 阴影）
_LAT = {
    'mono': '/usr/share/fonts/truetype/jetbrains-mono/JetBrainsMono-Regular.ttf',
    'body': '/usr/share/fonts/opentype/inter/Inter-Medium.otf',
    'bold': '/usr/share/fonts/opentype/inter/Inter-Bold.otf',
    'title': '/usr/share/fonts/opentype/inter/Inter-ExtraBold.otf',
    'cond': '/usr/share/fonts/opentype/inter/Inter-Regular.otf',
    'reg': '/usr/share/fonts/opentype/inter/Inter-Regular.otf',
}
_latf = {}


def lat_font(kind, sz):
    import os
    k = (kind, max(6, int(round(sz))))
    if k not in _latf:
        path = _LAT.get(kind, _LAT['reg'])
        _latf[k] = ImageFont.truetype(path, k[1]) if os.path.exists(path) else font(sz)
    return _latf[k]


# RBXFONT=<文件夹>：里面有 Roboto-*.ttf、RobotoCondensed-*.ttf 时用真字体画（em = TextSize ÷ 1.1719：Roblox 的 TextSize 是升部 + 降部的高，
#   Roboto 是 (1900 + 500) / 2048）；没给照旧用相近的字体代
def _rfont_files():
    import os
    d = os.environ.get('RBXFONT')
    out = {}
    if d and os.path.isdir(d):
        for root, _, fs in os.walk(d):
            for f in fs:
                if f.endswith('.ttf') and 'Italic' not in f:
                    out[f[:-4]] = os.path.join(root, f)
    return out


_RF = None
REAL_K = 1.171875


def real_face(it, bold=False):
    """这个字标签在游戏里用的真字体文件（只认 Roboto / RobotoCondensed）"""
    global _RF
    if _RF is None:
        _RF = _rfont_files()
    if not _RF:
        return None
    ff, fw, name = it.get('ff') or '', it.get('fw') or 'Regular', it.get('font') or ''
    if ff:
        fam = 'RobotoCondensed' if 'RobotoCondensed' in ff else ('Roboto' if '/Roboto.' in ff else None)
    else:
        fam, fw = ('RobotoCondensed' if name == 'RobotoCondensed' else ('Roboto' if name == 'Roboto' else None)), 'Regular'
    if not fam:
        return None
    if bold:
        fw = 'Bold'
    order = {'Thin': ['Thin', 'Light'], 'ExtraLight': ['Light'], 'Light': ['Light'], 'Regular': ['Regular'], 'Medium': ['Medium', 'Regular'],
             'SemiBold': ['Bold'], 'Bold': ['Bold'], 'ExtraBold': ['Bold'], 'Heavy': ['Bold']}.get(fw, ['Regular'])
    for w in order + ['Regular']:
        p = _RF.get(fam + '-' + w)
        if p:
            return p
    return None


_rff = {}


def real_font(path, ts):
    k = (path, round(ts / REAL_K * 4) / 4)
    if k not in _rff:
        _rff[k] = ImageFont.truetype(path, k[1])
    return _rff[k]


def font_kind(name):
    if not name:
        return None
    if 'Mono' in name or name == 'Code':
        return 'mono'
    if 'Condensed' in name:
        return 'cond'
    if 'ExtraBold' in name or 'Black' in name or 'Heavy' in name:
        return 'title'
    if 'Bold' in name:
        return 'bold'
    if name == 'Roboto':   # 12-05：全游戏的正文换成 Roboto 常规体——用 Inter Regular 代（细一档）
        return 'reg'
    if 'Medium' in name or name in ('Gotham', 'BuilderSans', 'SourceSans', 'Arial', 'Legacy'):
        return 'body'
    return 'reg'


def is_cjk(ch):
    return ord(ch) >= 0x2E80


def parse_rich(t, col, sz, k):
    """RichText：<font color= size= weight= family=>、<b>：拆成一段段 (字, 颜色, 字号, 粗)；k = 渲染字号 / 原本字号"""
    import re, html
    runs, stack, pos = [], [(col, sz, False)], 0
    for m in re.finditer(r'<(/?)(\w+)([^>]*)>', t):
        if m.start() > pos:
            runs.append((html.unescape(t[pos:m.start()]),) + stack[-1])
        pos = m.end()
        closing, tag, attrs = m.group(1), m.group(2).lower(), m.group(3)
        if closing:
            if len(stack) > 1:
                stack.pop()
            continue
        c0, s0, b0 = stack[-1]
        if tag == 'font':
            mc = re.search(r'color\s*=\s*"#([0-9a-fA-F]{6})"', attrs)
            if mc:
                c0 = tuple(int(mc.group(1)[i:i + 2], 16) for i in (0, 2, 4))
            ms = re.search(r'size\s*=\s*"([\d.]+)"', attrs)
            if ms:
                s0 = float(ms.group(1)) * k
            if re.search(r'weight\s*=\s*"(bold|heavy|extrabold|semibold|[6-9]00)"', attrs, re.I):
                b0 = True
        elif tag == 'b':
            b0 = True
        stack.append((c0, s0, b0))
    if pos < len(t):
        runs.append((html.unescape(t[pos:]),) + stack[-1])
    return runs


def text_runs(it, ts, base_col):
    """一个字标签的字拆成能画的小段：[(字, PIL 字体, 横向压缩, 描边宽, 颜色)]"""
    kind = font_kind(it.get('font'))
    t = it.get('text') or ''
    if it.get('rich'):
        k = ts / max(1e-6, it.get('tsz') or ts)
        runs = parse_rich(t, base_col, ts, k)
    else:
        runs = [(t, base_col, ts, False)]
    out = []
    for txt, col, sz, bold in runs:
        cur, curC = '', None
        for ch in txt + '\0':
            c = is_cjk(ch) if ch != '\0' else None
            if ch == '\0' or (cur and c != curC):
                if cur:
                    if curC:
                        heavy = bold or kind in ('bold', 'title')
                        out.append((cur, font(sz), 1.0, max(1, int(sz / 22 + 0.5)) if heavy else 0, col))
                    elif real_face(it, bold):
                        out.append((cur, real_font(real_face(it, bold), sz), 1.0, 0, col))
                    else:
                        kk = 'bold' if bold and kind not in ('title',) else kind
                        out.append((cur, lat_font(kk, sz / 1.319 if (_RF and kk == 'mono') else sz), 0.86 if kk == 'cond' else 1.0, 0, col))
                cur, curC = '', c
            if ch != '\0':
                cur += ch
                curC = c
    return out


def runs_width(d, runs):
    return sum(d.textlength(r[0], font=r[1]) * r[2] for r in runs)


def draw_runs(ov, runs, x, base, alpha, outline=None):
    """一段段画到 ov 上（同一条基线）：横向压缩的先画到小图上再压"""
    for txt, f, sx, stw, col in runs:
        wpx = ImageDraw.Draw(ov).textlength(txt, font=f)
        asc, desc = f.getmetrics()
        pad = 3 + stw
        im = Image.new('RGBA', (int(wpx + 2 * pad + 2), int(asc + desc + 2 * pad)), (0, 0, 0, 0))
        dd = ImageDraw.Draw(im)
        fill = tuple(int(v) for v in col) + (alpha,)
        if outline:
            dd.text((pad, pad + asc), txt, font=f, fill=outline, anchor='ls', stroke_width=max(1, stw) + 1, stroke_fill=outline)
        dd.text((pad, pad + asc), txt, font=f, fill=fill, anchor='ls', stroke_width=stw, stroke_fill=fill)
        if sx != 1.0:
            im = im.resize((max(1, int(im.width * sx)), im.height), Image.LANCZOS)
        ix, iy = int(round(x - pad * sx)), int(round(base - asc - pad))
        # 贴上去（超出画面的裁掉）
        x0, y0 = max(0, ix), max(0, iy)
        x1, y1 = min(ov.width, ix + im.width), min(ov.height, iy + im.height)
        if x1 > x0 and y1 > y0:
            ov.alpha_composite(im.crop((x0 - ix, y0 - iy, x1 - ix, y1 - iy)), (x0, y0))
        x += wpx * sx


def rgb(c):
    return tuple(int(v) for v in (c or [255, 255, 255]))


def grad_fill(size, base, g):
    """UIGradient 的颜色（乘在底色上，同 Roblox）；没给颜色就是纯底色"""
    w, h = size
    ck = g.get('ck')
    if not ck or all(tuple(c[1]) == (255, 255, 255) for c in ck):
        return Image.new('RGBA', size, tuple(base) + (255,))
    import numpy as np
    rot = math.radians(g.get('rot', 0))
    dx, dy = math.cos(rot), math.sin(rot)
    xs = (np.arange(w) / max(1, w - 1) - 0.5 - (g.get('ox') or 0))[None, :]
    ys = (np.arange(h) / max(1, h - 1) - 0.5 - (g.get('oy') or 0))[:, None]
    u = np.clip(xs * dx + ys * dy + 0.5, 0, 1)
    ts = [c[0] for c in sorted(ck)]
    out = np.zeros((h, w, 3))
    for ch in range(3):
        vs = [c[1][ch] for c in sorted(ck)]
        out[:, :, ch] = np.interp(u, ts, vs) * base[ch] / 255.0
    arr = np.dstack([out.astype('uint8'), np.full((h, w), 255, 'uint8')])
    return Image.fromarray(arr, 'RGBA')


def rotated_box(it, w, h, r, rot, ga):
    """转过角度的框：圆角、描边跟着一起转（Roblox 的 Rotation 绕自己的中心、顺时针）。先放大 4 倍画平的，转完再缩回来（细条才有抗锯齿）。
    12-06：原来只有「没圆角、没描边」的框会转——准星上竖着的小胶囊画成横的、斜条的黑描边留在原地是个没转的方框"""
    K = 4
    sw = (it.get('stW') or 0) if (it.get('st') and (it.get('stT') or 0) < 0.99) else 0
    pad = sw + 2
    Wt, Ht = int(math.ceil((w + 2 * pad) * K)), int(math.ceil((h + 2 * pad) * K))
    lay = Image.new('RGBA', (Wt, Ht), (0, 0, 0, 0))
    x0, y0 = pad * K, pad * K
    x1, y1 = x0 + w * K, y0 + h * K
    rr = min(r, w / 2, h / 2) * K
    if sw > 0:   # 描边往外描（外角是圆的：LineJoinMode 默认 Round）
        a = int(255 * (1 - (it.get('stT') or 0)) * ga)
        m = Image.new('L', (Wt, Ht), 0)
        md = ImageDraw.Draw(m)
        md.rounded_rectangle([x0 - sw * K, y0 - sw * K, x1 + sw * K, y1 + sw * K], radius=rr + sw * K, fill=255)
        md.rounded_rectangle([x0, y0, x1, y1], radius=rr, fill=0)
        col = Image.new('RGBA', (Wt, Ht), rgb(it['st']) + (0,))
        col.putalpha(m.point(lambda v: v * a // 255))
        lay.alpha_composite(col)
    bgT = it.get('bgT', 1)
    if it.get('bg') and bgT is not None and bgT < 0.999:
        a = int(255 * (1 - bgT) * ga)
        ImageDraw.Draw(lay).rounded_rectangle([x0, y0, x1, y1], radius=rr, fill=rgb(it['bg']) + (a,))
    lay = lay.rotate(-rot, resample=Image.BICUBIC, expand=True)
    return lay.resize((max(1, int(round(lay.width / K))), max(1, int(round(lay.height / K)))), Image.LANCZOS)


def grad_mask(w, h, g):
    """UIGradient 的透明度：Rotation 0 从左到右、90 从上到下（按 Roblox 的方向），返回 0～255 的不透明度遮罩"""
    import numpy as np
    w, h = max(1, int(math.ceil(w))), max(1, int(math.ceil(h)))
    kp = sorted(g['kp'])
    rot = math.radians(g.get('rot', 0))
    dx, dy = math.cos(rot), math.sin(rot)
    xs = (np.arange(w) / max(1, w - 1) - 0.5 - (g.get('ox') or 0))[None, :]
    ys = (np.arange(h) / max(1, h - 1) - 0.5 - (g.get('oy') or 0))[:, None]
    u = np.clip(xs * dx + ys * dy + 0.5, 0, 1)
    t = np.interp(u, [k[0] for k in kp], [k[1] for k in kp]) if len(kp) > 1 else np.full((h, w), kp[0][1])
    return Image.fromarray((255 * (1 - t)).clip(0, 255).astype('uint8'), 'L')


_icons = None


def icon_img(name):
    """照游戏里的解码方式还原 src/ReplicatedStorage/HudIcons.lua 的图（灰度 + 不透明度）"""
    global _icons
    import base64, re, os
    if _icons is None:
        _icons = {}
        p = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'src', 'ReplicatedStorage', 'HudIcons.lua')
        if os.path.exists(p):
            for k, w, h, f, d in re.findall(r'  (\w+) = \{ w = (\d+), h = (\d+), f = "(\w+)", d = "([^"]*)" \}', open(p, encoding='utf-8').read()):
                _icons[k] = (int(w), int(h), f, d)
    if name not in _icons:
        return None
    w, h, f, d = _icons[name]
    raw = base64.b64decode(d)
    px = bytearray(w * h * 2)
    o, i = 0, 0
    while i < len(raw):
        b = raw[i]
        if b == 0:
            o += raw[i + 1]; i += 2
        else:
            l, a = ((b >> 4) * 17, (b & 15) * 17) if f == 'la' else (255, b)
            px[o * 2], px[o * 2 + 1] = l, a
            o += 1; i += 1
    return Image.frombytes('LA', (w, h), bytes(px))


_pics = None


def pic_img(name):
    """照 HudArt.lua picDecode 还原 src/ReplicatedStorage/VehPics.lua 的写实车图（调色板 RGBA + 透明游程）"""
    global _pics
    import base64, re, os
    if _pics is None:
        _pics = {}
        p = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'src', 'ReplicatedStorage', 'VehPics.lua')
        if os.path.exists(p):
            txt = open(p, encoding='utf-8').read()
            m = re.search(r'w = (\d+), h = (\d+)', txt)
            _pics['_wh'] = (int(m.group(1)), int(m.group(2))) if m else (240, 120)
            for k, pal, d in re.findall(r'(\w+) = \{ p = "([^"]*)", d = "([^"]*)" \}', txt):
                _pics[k] = (pal, d)
    if name not in _pics:
        return None
    w, h = _pics['_wh']
    pal, d = _pics[name]
    pal, raw = base64.b64decode(pal), base64.b64decode(d)
    px = bytearray(w * h * 4)
    o, i = 0, 0
    while i < len(raw) and o < w * h:
        b = raw[i]
        if b == 0:
            o += raw[i + 1]; i += 2
        else:
            q = (b - 1) * 4
            px[o * 4:o * 4 + 4] = pal[q:q + 4]
            o += 1; i += 1
    return Image.frombytes('RGBA', (w, h), bytes(px))


_apics = None


def apic_img(name, k=2):
    """照 HudArt.lua picPixels 还原 src/ReplicatedStorage/AmmoPics.lua 的写实弹种图（每张自己的宽高；「#g」= 去色；k = 1 用 1 倍那套 pics1）：
       调色板 RGBA（透明度 0 的颜色是透明边外扩的边缘色）+ 透明游程（0, 个数）+ 同色游程（f = "r"：255, 个数 = 上一个像素再重复几个）"""
    global _apics
    import base64, re, os
    if _apics is None:
        _apics = {1: {}, 2: {}}
        p = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'src', 'ReplicatedStorage', 'AmmoPics.lua')
        if os.path.exists(p):
            txt = open(p, encoding='utf-8').read()
            pat = r'(\w+) = \{ w = (\d+), h = (\d+), (?:f = "(\w+)", )?p = "([^"]*)", d = "([^"]*)" \}'
            i1 = txt.find('\n  pics1 = {')
            for kk, part in ((2, txt[:i1] if i1 >= 0 else txt), (1, txt[i1:] if i1 >= 0 else '')):
                for nm, w, h, f, pal, d in re.findall(pat, part):
                    _apics[kk][nm] = (int(w), int(h), f, pal, d)
    gray = name.endswith('#g')
    key = name[:-2] if gray else name
    tb = _apics[1] if (k == 1 and key in _apics[1]) else _apics[2]
    if key not in tb:
        return None
    w, h, f, pal, d = tb[key]
    pal, raw = bytearray(base64.b64decode(pal)), base64.b64decode(d)
    if gray:
        for q in range(0, len(pal), 4):
            l = int(pal[q] * 0.299 + pal[q + 1] * 0.587 + pal[q + 2] * 0.114 + 0.5)
            pal[q], pal[q + 1], pal[q + 2] = l, l, l
    px = bytearray(w * h * 4)
    o, i = 0, 0
    while i < len(raw) and o < w * h:
        b = raw[i]
        if b == 0:
            o += raw[i + 1]; i += 2
        elif f == 'r' and b == 255:
            n = raw[i + 1]
            last = px[(o - 1) * 4:o * 4]
            for _ in range(n):
                px[o * 4:o * 4 + 4] = last
                o += 1
            i += 2
        else:
            q = (b - 1) * 4
            px[o * 4:o * 4 + 4] = pal[q:q + 4]
            o += 1; i += 1
    return Image.frombytes('RGBA', (w, h), bytes(px))


_actpics = None


def actpic_img(name):
    """src/ReplicatedStorage/ActionPics.lua 的立体图标（编码同弹种图；「#g」= 去色）"""
    global _actpics
    import base64, re, os
    if _actpics is None:
        _actpics = {}
        p = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'src', 'ReplicatedStorage', 'ActionPics.lua')
        if os.path.exists(p):
            txt = open(p, encoding='utf-8').read()
            for nm, w, h, f, pal, d in re.findall(r'(\w+) = \{ w = (\d+), h = (\d+), (?:f = "(\w+)", )?p = "([^"]*)", d = "([^"]*)" \}', txt):
                _actpics[nm] = (int(w), int(h), f, pal, d)
    gray = name.endswith('#g')
    key = name[:-2] if gray else name
    if key not in _actpics:
        return None
    w, h, f, pal, d = _actpics[key]
    pal, raw = bytearray(base64.b64decode(pal)), base64.b64decode(d)
    if gray:
        for q in range(0, len(pal), 4):
            l = int(pal[q] * 0.299 + pal[q + 1] * 0.587 + pal[q + 2] * 0.114 + 0.5)
            pal[q], pal[q + 1], pal[q + 2] = l, l, l
    px = bytearray(w * h * 4)
    o, i = 0, 0
    while i < len(raw) and o < w * h:
        b = raw[i]
        if b == 0:
            o += raw[i + 1]; i += 2
        elif f == 'r' and b == 255:
            n = raw[i + 1]
            last = px[(o - 1) * 4:o * 4]
            for _ in range(n):
                px[o * 4:o * 4 + 4] = last
                o += 1
            i += 2
        else:
            q = (b - 1) * 4
            px[o * 4:o * 4 + 4] = pal[q:q + 4]
            o += 1; i += 1
    return Image.frombytes('RGBA', (w, h), bytes(px))


_spics = None


def spic_img(name):
    """src/ReplicatedStorage/StorePics.lua 的写实挂弹图（编码同弹种图，宽高都是 size，裁成圆）"""
    global _spics
    import base64, re, os
    if _spics is None:
        _spics = {'_s': 64}
        p = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'src', 'ReplicatedStorage', 'StorePics.lua')
        if os.path.exists(p):
            txt = open(p, encoding='utf-8').read()
            m = re.search(r'size = (\d+)', txt)
            _spics['_s'] = int(m.group(1)) if m else 64
            for nm, f, pal, d in re.findall(r'(\w+) = \{ (?:f = "(\w+)", )?p = "([^"]*)", d = "([^"]*)" \}', txt):
                _spics[nm] = (f, pal, d)
    if name not in _spics:
        return None
    w = h = _spics['_s']
    f, pal, d = _spics[name]
    pal, raw = base64.b64decode(pal), base64.b64decode(d)
    px = bytearray(w * h * 4)
    o, i = 0, 0
    while i < len(raw) and o < w * h:
        b = raw[i]
        if b == 0:
            o += raw[i + 1]; i += 2
        elif f == 'r' and b == 255:
            last = px[(o - 1) * 4:o * 4]
            for _ in range(raw[i + 1]):
                px[o * 4:o * 4 + 4] = last
                o += 1
            i += 2
        else:
            q = (b - 1) * 4
            px[o * 4:o * 4 + 4] = pal[q:q + 4]
            o += 1; i += 1
    return Image.frombytes('RGBA', (w, h), bytes(px))


_atop = None


def atop_img(name):
    """src/ReplicatedStorage/AirTop.lua 的飞机俯视图（白色，4 位不透明度游程码：0x00 n 透明、0x0F n 不透明、别的一个半透明像素）"""
    global _atop
    import base64, re, os
    if _atop is None:
        _atop = ({}, {})
        p = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'src', 'ReplicatedStorage', 'AirTop.lua')
        if os.path.exists(p):
            txt = open(p, encoding='utf-8').read()
            for nm, s_, x, y, w, h in re.findall(r'\["([^"]+)"\] = \{ (\d+), (\d+), (\d+), (\d+), (\d+) \},', txt):
                _atop[0][nm] = (int(w), int(h))
            for nm, d in re.findall(r'\["([^"]+)"\] = "([^"]*)",', txt):
                _atop[1][nm] = d
    if name not in _atop[0] or name not in _atop[1]:
        return None
    w, h = _atop[0][name]
    raw = base64.b64decode(_atop[1][name])
    px = bytearray(w * h * 2)
    o, i = 0, 0
    while i < len(raw) and o < w * h:
        b = raw[i]
        if b == 0:
            o += raw[i + 1]; i += 2
        elif b == 15:
            for _ in range(raw[i + 1]):
                if o < w * h:
                    px[o * 2], px[o * 2 + 1] = 255, 255
                o += 1
            i += 2
        else:
            px[o * 2], px[o * 2 + 1] = 255, b * 17
            o += 1; i += 1
    return Image.frombytes('LA', (w, h), bytes(px))


# Roblox 自带的贴图、图标字体（12-27）：文件是 Roblox 的，不放进仓库——环境变量 RBXTEX = 放 textures/… 的文件夹、RBXICON = 放 Font_BuilderIcons-*.ttf 的文件夹；
#   没给就不画（图标画一个小方框）
_tex = {}


def tex_img(path):
    import os
    if path not in _tex:
        root = os.environ.get('RBXTEX')
        f = os.path.join(root, path) if root else None
        _tex[path] = Image.open(f).convert('RGBA') if f and os.path.exists(f) else None
    return _tex[path]


def tex_layer(it, w, h):
    """一张自带贴图按 ScaleType 铺成 w × h（Stretch / Tile / Slice / Fit / Crop），染色、透明度、渐变都乘上"""
    src = tex_img(it['tex'])
    w, h = max(1, int(round(w))), max(1, int(round(h)))
    if src is None:
        return None
    if it.get('irect'):
        q = it['irect']
        src = src.crop((int(q[0]), int(q[1]), int(q[0] + q[2]), int(q[1] + q[3])))
    sty = it.get('sty')
    if sty == 'Tile' and it.get('tile'):
        tw, th = max(1, int(round(it['tile'][0]))), max(1, int(round(it['tile'][1])))
        t = src.resize((tw, th), Image.BILINEAR)
        im = Image.new('RGBA', (w, h), (0, 0, 0, 0))
        for yy in range(0, h, th):
            for xx in range(0, w, tw):
                im.paste(t, (xx, yy))
    elif sty == 'Slice' and it.get('slice'):
        x0, y0, x1, y1, k = it['slice']
        sw, sh = src.size
        im = Image.new('RGBA', (w, h), (0, 0, 0, 0))
        cx = [0, min(w, int(round(x0 * k))), max(0, w - int(round((sw - x1) * k))), w]
        cy = [0, min(h, int(round(y0 * k))), max(0, h - int(round((sh - y1) * k))), h]
        sx, sy = [0, int(x0), int(x1), sw], [0, int(y0), int(y1), sh]
        for i in range(3):
            for j in range(3):
                dw, dh = cx[i + 1] - cx[i], cy[j + 1] - cy[j]
                if dw > 0 and dh > 0 and sx[i + 1] > sx[i] and sy[j + 1] > sy[j]:
                    im.paste(src.crop((sx[i], sy[j], sx[i + 1], sy[j + 1])).resize((dw, dh), Image.BILINEAR), (cx[i], cy[j]))
    elif sty in ('Fit', 'Crop'):
        sw, sh = src.size
        k = (min if sty == 'Fit' else max)(w / sw, h / sh)
        t = src.resize((max(1, int(round(sw * k))), max(1, int(round(sh * k)))), Image.BILINEAR)
        im = Image.new('RGBA', (w, h), (0, 0, 0, 0))
        im.paste(t, ((w - t.width) // 2, (h - t.height) // 2))
    else:
        im = src.resize((w, h), Image.BILINEAR)
    c = rgb(it.get('ic'))
    r_, g_, b_, a_ = im.split()
    im = Image.merge('RGBA', [r_.point(lambda v: v * c[0] // 255), g_.point(lambda v: v * c[1] // 255), b_.point(lambda v: v * c[2] // 255), a_])
    al = a_.point(lambda v: int(v * (1 - (it.get('iT') or 0)) * (it.get('ga', 1) or 1)))
    g = it.get('grad')
    if g and g.get('en', True):
        al = ImageChops.multiply(al, grad_mask(w, h, g))
        if g.get('ck'):
            im = Image.merge('RGBA', list(ImageChops.multiply(im.convert('RGB'), grad_fill((w, h), (255, 255, 255), g).convert('RGB')).split()) + [al])
    r = it.get('corner') or 0
    if r > 0.5:
        m = Image.new('L', (w, h), 0)
        ImageDraw.Draw(m).rounded_rectangle([0, 0, w - 1, h - 1], radius=min(r, w / 2, h / 2), fill=255)
        al = ImageChops.multiply(al, m)
    im.putalpha(al)
    return im


_icf = {}


def icon_font(bold, sz):
    import os
    k = (bold, max(6, int(round(sz))))
    if k not in _icf:
        f = os.path.join(os.environ.get('RBXICON') or '', 'Font_BuilderIcons-%s.ttf' % ('Filled' if bold else 'Regular'))
        _icf[k] = ImageFont.truetype(f, k[1], layout_engine=ImageFont.Layout.RAQM) if os.path.exists(f) else None
    return _icf[k]


# 3D 小窗（ViewportFrame）：uidump.lua 导出的零件，用深度缓冲画（12-27）。光照同 Roblox 的小窗：颜色 ×（环境光 + 平行光 × 夹角）；
#   透明的零件最后按远近从后往前叠
_unit = {}


def unit_mesh(kind):
    """单位零件的三角形：顶点 (n, 3, 3)、法线 (n, 3, 3)"""
    import numpy as np
    if kind in _unit:
        return _unit[kind]
    T, N = [], []

    def quad(a, b, c, d, n):
        T.extend([[a, b, c], [a, c, d]])
        N.extend([[n, n, n], [n, n, n]])

    h = 0.5
    if kind == 'Cylinder':
        k = 20
        for i in range(k):
            a0, a1 = 2 * math.pi * i / k, 2 * math.pi * (i + 1) / k
            p0, p1 = (math.cos(a0) * h, math.sin(a0) * h), (math.cos(a1) * h, math.sin(a1) * h)
            n0, n1 = (0, p0[0] * 2, p0[1] * 2), (0, p1[0] * 2, p1[1] * 2)
            T.append([(-h, *p0), (h, *p0), (h, *p1)]); N.append([n0, n0, n1])
            T.append([(-h, *p0), (h, *p1), (-h, *p1)]); N.append([n0, n1, n1])
            for sx in (-h, h):
                T.append([(sx, 0, 0), (sx, *p0), (sx, *p1)]); N.append([(sx * 2, 0, 0)] * 3)
    elif kind == 'Ball':
        m, k = 10, 16

        def sp(i, j):
            t, f = math.pi * i / m, 2 * math.pi * j / k
            return (math.sin(t) * math.cos(f) * h, math.cos(t) * h, math.sin(t) * math.sin(f) * h)
        for i in range(m):
            for j in range(k):
                a, b, c, d = sp(i, j), sp(i + 1, j), sp(i + 1, j + 1), sp(i, j + 1)
                for tr in ((a, b, c), (a, c, d)):
                    T.append(list(tr)); N.append([tuple(2 * v for v in q) for q in tr])
    elif kind in ('Wedge', 'WedgePart'):
        s2 = 1 / math.sqrt(2)
        v = [(-h, -h, -h), (h, -h, -h), (-h, -h, h), (h, -h, h), (-h, h, h), (h, h, h)]
        quad(v[0], v[1], v[3], v[2], (0, -1, 0)); quad(v[2], v[3], v[5], v[4], (0, 0, 1)); quad(v[0], v[4], v[5], v[1], (0, s2, -s2))
        T.extend([[v[0], v[2], v[4]], [v[1], v[5], v[3]]]); N.extend([[(-1, 0, 0)] * 3, [(1, 0, 0)] * 3])
    elif kind in ('CornerWedge', 'CornerWedgePart'):
        v = [(-h, -h, -h), (h, -h, -h), (-h, -h, h), (h, -h, h), (h, h, -h)]
        for tr in ((0, 1, 3), (0, 3, 2), (0, 4, 1), (1, 4, 3), (0, 2, 4), (2, 3, 4)):
            a, b, c = (np.array(v[i], float) for i in tr)
            n = np.cross(b - a, c - a); n = n / (np.linalg.norm(n) or 1)
            if np.dot(n, (a + b + c) / 3 - np.array([0.1, -0.2, -0.1])) < 0:
                n = -n
            T.append([v[i] for i in tr]); N.append([tuple(n)] * 3)
    else:
        for ax in range(3):
            for sg in (-1, 1):
                u, w = (ax + 1) % 3, (ax + 2) % 3
                q = []
                for a, b in ((-h, -h), (h, -h), (h, h), (-h, h)):
                    p = [0, 0, 0]; p[ax], p[u], p[w] = sg * h, a, b
                    q.append(tuple(p))
                n = [0, 0, 0]; n[ax] = sg
                quad(*q, tuple(n))
    _unit[kind] = (np.array(T, float), np.array(N, float))
    return _unit[kind]


def vp_layer(d, w, h):
    import numpy as np
    w, h = max(2, int(round(w))), max(2, int(round(h)))
    c = d['cam']
    eye, Rc = np.array(c[:3], float), np.array(c[3:12], float).reshape(3, 3)
    foc = (h / 2) / math.tan(math.radians(d['fov']) / 2)
    amb, lc = np.array(d['amb'], float) / 255, np.array(d['lc'], float) / 255
    ld = np.array(d['ld'], float); ld = ld / (np.linalg.norm(ld) or 1)
    img = np.zeros((h, w, 3), np.float32); A = np.zeros((h, w), np.float32); Z = np.full((h, w), 1e9, np.float32)
    jobs = []
    for p in d['parts']:
        k = p[0]
        if k == 'MeshPart':
            k = 'Block'
        T, N = unit_mesh(k)
        size, pos, Rp = np.array(p[1:4], float), np.array(p[4:7], float), np.array(p[7:16], float).reshape(3, 3)
        V = (T * size) @ Rp.T + pos
        M = (N / np.maximum(size, 1e-3)) @ Rp.T
        M /= np.maximum(np.linalg.norm(M, axis=2, keepdims=True), 1e-6)
        C = (V - eye) @ Rc
        tr = p[19]
        lum = amb + lc * np.maximum(0, -(M @ ld))[..., None]
        col = np.clip(np.array(p[16:19], float) / 255 * lum, 0, 1)
        if len(p) > 20 and p[20] == 'Neon':
            col = np.broadcast_to(np.array(p[16:19], float) / 255, col.shape)
        jobs.append((tr, float(-C[..., 2].mean()), C, col, V, M))
    solid = [j for j in jobs if j[0] <= 0.01]
    glass = sorted([j for j in jobs if j[0] > 0.01], key=lambda j: -j[1])
    for grp, opaque in ((solid, True), (glass, False)):
        for tr, _, C, col, V, M in grp:
            face = np.einsum('ij,ij->i', M.mean(1), eye - V.mean(1)) > 0
            for t in np.nonzero(face)[0]:
                q = C[t]
                if (q[:, 2] > -0.05).any():
                    continue
                iz = 1 / -q[:, 2]
                x, y = w / 2 + q[:, 0] * foc * iz, h / 2 - q[:, 1] * foc * iz
                x0, x1 = max(0, int(x.min())), min(w - 1, int(x.max()) + 1)
                y0, y1 = max(0, int(y.min())), min(h - 1, int(y.max()) + 1)
                if x1 < x0 or y1 < y0:
                    continue
                den = (y[1] - y[2]) * (x[0] - x[2]) + (x[2] - x[1]) * (y[0] - y[2])
                if abs(den) < 1e-6:
                    continue
                X, Y = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
                a = ((y[1] - y[2]) * (X - x[2]) + (x[2] - x[1]) * (Y - y[2])) / den
                b = ((y[2] - y[0]) * (X - x[2]) + (x[0] - x[2]) * (Y - y[2])) / den
                g = 1 - a - b
                z = 1 / np.maximum(a * iz[0] + b * iz[1] + g * iz[2], 1e-9)
                zz = Z[y0:y1 + 1, x0:x1 + 1]
                m = (a >= -1e-4) & (b >= -1e-4) & (g >= -1e-4) & (z < zz)
                if not m.any():
                    continue
                cc = a[..., None] * col[t][0] + b[..., None] * col[t][1] + g[..., None] * col[t][2]
                I, Al = img[y0:y1 + 1, x0:x1 + 1], A[y0:y1 + 1, x0:x1 + 1]
                if opaque:
                    zz[m] = z[m]; I[m] = cc[m]; Al[m] = 1
                else:
                    al = 1 - tr
                    na = al + Al[m] * (1 - al)
                    I[m] = (cc[m] * al + I[m] * (Al[m] * (1 - al))[:, None]) / np.maximum(na, 1e-6)[:, None]
                    Al[m] = na
    tint = np.array(d.get('ic') or [255, 255, 255], float) / 255
    out = np.dstack([np.clip(img * tint, 0, 1) * 255, A * (1 - (d.get('iT') or 0)) * 255]).astype(np.uint8)
    return Image.fromarray(out, 'RGBA')


VPIMG = {}   # 视口名 → 图片（命令行 vp:名字=图片.png）
def quad_layer(it):
    """机头的全息标记：3D 的一块面（hudshot 导出了四个角在屏幕上的位置）——图按透视贴到这四个角上"""
    src = icon_img(it.get('icon'))
    if src is None:
        return None
    import numpy as np
    sw, sh = src.size
    L, A = src.split()
    tint = rgb(it.get('ic'))
    rgbI = Image.merge('RGB', [L.point(lambda v, c=c: v * c // 255) for c in tint])
    rgbI.putalpha(A.point(lambda v: int(v * (1 - (it.get('iT') or 0)))))
    M, B = [], []
    for (x, y), (u, v) in zip([tuple(p) for p in it['quad']], [(0, 0), (sw, 0), (sw, sh), (0, sh)]):
        M.append([x, y, 1, 0, 0, 0, -u * x, -u * y])
        B.append(u)
        M.append([0, 0, 0, x, y, 1, -v * x, -v * y])
        B.append(v)
    coef = np.linalg.solve(np.array(M, float), np.array(B, float))
    return rgbI.transform((W, H), Image.PERSPECTIVE, tuple(coef), Image.BILINEAR)


def main():
    global W, H
    for a in sys.argv[4:]:
        if a.startswith('vp:') and '=' in a:
            k, v = a[3:].split('=', 1)
            VPIMG[k] = v
        elif a.startswith('size='):   # size=1920x1080：hudshot 用 vp=1920x1080 排的版
            W, H = (int(v) for v in a[5:].split('x'))
    items = json.load(open(sys.argv[1], encoding='utf-8'))
    # SS=2（环境变量）：按 2 倍大画再缩回来，圆、描边有抗锯齿（Roblox 画的界面本来就是抗锯齿的；不然一圈挨一圈的描边之间露出漏缝）
    wh = __import__('os').environ.get('WH')   # 环境变量 WH=宽x高（手机横屏的截图）
    if wh and 'x' in wh:
        W, H = (int(v) for v in wh.split('x', 1))
    ss = int(__import__('os').environ.get('SS', '1'))
    W0, H0 = W, H
    if ss > 1:
        W, H = W * ss, H * ss
        for it in items:
            for k in ('x', 'y', 'w', 'h', 'corner', 'stW', 'ts'):
                if isinstance(it.get(k), (int, float)):
                    it[k] = it[k] * ss
            if it.get('clip'):
                c = it['clip']
                it['clip'] = [v * ss for v in c[:4]] + ([c[4] * ss] if len(c) > 4 else [])
            if it.get('quad'):
                it['quad'] = [[q[0] * ss, q[1] * ss] for q in it['quad']]
            if it.get('tile'):   # 平铺的一块、九宫格的缩放：按屏幕像素写的，跟着放大
                it['tile'] = [v * ss for v in it['tile']]
            if it.get('slice') and len(it['slice']) > 4:
                it['slice'][4] = it['slice'][4] * ss
    out = sys.argv[2]
    if len(sys.argv) > 3 and sys.argv[3] != '-':
        bg = Image.open(sys.argv[3]).convert('RGBA').resize((W, H))
    else:
        bg = Image.new('RGBA', (W, H), (34, 40, 46, 255))
        d0 = ImageDraw.Draw(bg)
        for y in range(H):   # 夜里的天和地：上暗下亮一点
            c = int(40 + 30 * y / H)
            d0.line([(0, y), (W, y)], fill=(c, c + 6, c + 12, 255))
    for it in items:   # 瞄准镜的调色（SightCC）：先淡色、再压反差、加减亮度，最后乘镜片的颜色
        if it.get('cc'):
            import numpy as np
            r, g, b, sat, con, bri = it['cc']
            a = np.asarray(bg.convert('RGB')).astype('float32') / 255
            lum = (a @ np.array([0.2126, 0.7152, 0.0722], 'float32'))[..., None]
            a = lum + (a - lum) * (1 + sat)
            a = (a - 0.5) * (1 + con) + 0.5 + bri
            a = np.clip(a, 0, 1) * np.array([r, g, b], 'float32')
            bg = Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype('uint8'), 'RGB').convert('RGBA')
    items = [dict(it, _i=i) for i, it in enumerate(items) if not it.get('cc')]
    items.sort(key=lambda it: (it.get('order', 0), it['_i']))
    img = bg
    for it in items:
        if it.get('quad'):
            lay = quad_layer(it)
            if lay is not None:
                img = Image.alpha_composite(img, lay)
            continue
        x, y, w, h = it['x'], it['y'], it['w'], it['h']
        if w <= 0 or h <= 0 or x > W or y > H or x + w < 0 or y + h < 0:
            continue
        ga = it.get('ga', 1) or 1
        ov = Image.new('RGBA', (W, H), (0, 0, 0, 0))
        d = ImageDraw.Draw(ov)
        box = [x, y, x + w, y + h]
        r = it.get('corner') or 0
        rot = it.get('rot') or 0
        bgT = it.get('bgT', 1)
        # 转过角度、带圆角或描边的框（准星上的小胶囊、斜条）：整个一起转
        rotbox = (abs(rot) > 0.5 and not it.get('grad') and not it.get('stGrad') and not it.get('text')
                  and (r > 0.5 or (it.get('st') and (it.get('stT') or 0) < 0.99)))
        if rotbox:
            lay = rotated_box(it, w, h, r, rot, ga)
            ox, oy = int(round(x + w / 2 - lay.width / 2)), int(round(y + h / 2 - lay.height / 2))
            if ox < 0 or oy < 0:
                lay = lay.crop((max(0, -ox), max(0, -oy), lay.width, lay.height))
                ox, oy = max(0, ox), max(0, oy)
            if lay.width > 0 and lay.height > 0:
                ov.alpha_composite(lay, (ox, oy))
        elif it.get('bg') and bgT is not None and bgT < 0.999:
            a = int(255 * (1 - bgT) * ga)
            col = rgb(it['bg']) + (a,)
            if it.get('grad'):
                m = grad_mask(w, h, it['grad'])
                fill = grad_fill(m.size, rgb(it['bg']), it['grad'])
                al = m.point(lambda v: int(v * (1 - bgT) * ga))
                if r > 0.5:   # 圆角：按圆角再裁一下
                    rm = Image.new('L', m.size, 0)
                    ImageDraw.Draw(rm).rounded_rectangle([0, 0, m.size[0] - 1, m.size[1] - 1], radius=min(r, w / 2, h / 2), fill=255)
                    al = ImageChops.multiply(al, rm)
                fill.putalpha(al)
                if abs(rot) > 0.5:   # 转过的（雷达屏的扫描线、余辉、跟踪扇面）：同 Roblox 绕自己的中心转，渐变跟着转
                    cx, cy = x + w / 2, y + h / 2
                    fr = fill.rotate(-rot, resample=Image.BICUBIC, expand=True)
                    ox, oy = int(round(cx - fr.width / 2)), int(round(cy - fr.height / 2))
                    if -ox < fr.width and -oy < fr.height and ox < W and oy < H:   # 整块在屏幕外面的不画（转了角度的大块渐变：瞄准镜的圆框）
                        if ox < 0 or oy < 0:
                            fr = fr.crop((max(0, -ox), max(0, -oy), fr.width, fr.height))
                            ox, oy = max(0, ox), max(0, oy)
                        ov.alpha_composite(fr, (ox, oy))
                else:
                    ov.alpha_composite(fill, (int(x), int(y)))
            elif abs(rot) > 0.5 and r <= 0.5:
                cx, cy = x + w / 2, y + h / 2
                ca, sa = math.cos(math.radians(rot)), math.sin(math.radians(rot))
                pts = [(cx + px * ca - py * sa, cy + px * sa + py * ca) for px, py in ((-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2))]
                d.polygon(pts, fill=col)
            elif r > 0.5:
                d.rounded_rectangle(box, radius=min(r, w / 2, h / 2), fill=col)
            else:
                d.rectangle(box, fill=col)
        if it.get('vp') and (VPIMG.get(it['vp']) or (it.get('vpd') or {}).get('parts')) and int(w) > 0 and int(h) > 0:   # 视口：贴上另外拍的 3D 画面，或者照导出的零件画（有圆角的按圆角裁）
            if VPIMG.get(it['vp']):
                src = Image.open(VPIMG[it['vp']]).convert('RGBA').resize((int(round(w)), int(round(h))), Image.LANCZOS)
            else:
                src = vp_layer(it['vpd'], w, h)
            if r > 0.5:
                mk = Image.new('L', src.size, 0)
                ImageDraw.Draw(mk).rounded_rectangle([0, 0, src.size[0] - 1, src.size[1] - 1], radius=min(r, src.size[0] / 2, src.size[1] / 2), fill=255)
                src.putalpha(ImageChops.multiply(src.getchannel('A'), mk))
            ov.alpha_composite(src, (int(round(x)), int(round(y))))
        pic_done = False
        if (it.get('pic') or it.get('apic') or it.get('actpic') or it.get('spic')) and (it.get('iT') or 0) < 0.99 and int(w) > 0 and int(h) > 0:   # 写实车图（ScaleType Fit 按比例塞进框里）/ 弹种图（铺满）/ 立体图标
            src = apic_img(it['apic'], it.get('apicK') or 2) if it.get('apic') else (actpic_img(it['actpic']) if it.get('actpic') else (spic_img(it['spic']) if it.get('spic') else pic_img(it['pic'])))
            if src is not None:
                sw, sh = src.size
                k = min(w / sw, h / sh) if it.get('fit') else None
                tw, th = (int(round(sw * k)), int(round(sh * k))) if k else (int(round(w)), int(round(h)))
                if tw > 0 and th > 0:
                    im2 = src.resize((tw, th), Image.LANCZOS)
                    tint = rgb(it.get('ic'))
                    if tint != (255, 255, 255):
                        r_, g_, b_, a_ = im2.split()
                        im2 = Image.merge('RGBA', [r_.point(lambda v, c=tint[0]: v * c // 255), g_.point(lambda v, c=tint[1]: v * c // 255),
                                                   b_.point(lambda v, c=tint[2]: v * c // 255), a_])
                    a_ = im2.split()[3].point(lambda v: int(v * (1 - (it.get('iT') or 0)) * ga))
                    g = it.get('grad')
                    if g and g.get('en', True):   # 图上的 UIGradient（同 Roblox：渐变的颜色乘在图上、透明度也乘；弹种图左边「先压暗、后透明」）
                        a_ = ImageChops.multiply(a_, grad_mask(tw, th, g))
                        if g.get('ck'):
                            cm = grad_fill((tw, th), (255, 255, 255), g).convert('RGB')
                            im2 = Image.merge('RGBA', list(ImageChops.multiply(im2.convert('RGB'), cm).split()) + [a_])
                    im2.putalpha(a_)
                    ov.alpha_composite(im2, (int(round(x + (w - tw) / 2)), int(round(y + (h - th) / 2))))
                    pic_done = True
        if it.get('tex') and (it.get('iT') or 0) < 0.995:
            tl = tex_layer(it, w, h)
            pic_done = True
            if tl is not None:
                if abs(rot) > 0.5:
                    cx, cy = x + w / 2, y + h / 2
                    tl = tl.rotate(-rot, resample=Image.BICUBIC, expand=True)
                    ox, oy = int(round(cx - tl.width / 2)), int(round(cy - tl.height / 2))
                else:
                    ox, oy = int(round(x)), int(round(y))
                if ox < W and oy < H and ox + tl.width > 0 and oy + tl.height > 0:
                    if ox < 0 or oy < 0:
                        tl = tl.crop((max(0, -ox), max(0, -oy), tl.width, tl.height))
                        ox, oy = max(0, ox), max(0, oy)
                    ov.alpha_composite(tl.crop((0, 0, min(tl.width, W - ox), min(tl.height, H - oy))), (ox, oy))
        if not pic_done and (it.get('icon') or it.get('atop')) and (it.get('iT') or 0) < 0.99:
            src = atop_img(it['atop']) if it.get('atop') else icon_img(it['icon'])
            if src is not None and int(w) > 0 and int(h) > 0:
                src = src.resize((max(1, int(round(w))), max(1, int(round(h)))), Image.LANCZOS)
                L, A = src.split()
                tint = rgb(it.get('ic'))
                rgbI = Image.merge('RGB', [L.point(lambda v, c=c: v * c // 255) for c in tint])
                A = A.point(lambda v: int(v * (1 - (it.get('iT') or 0)) * ga))
                rgbI.putalpha(A)
                if abs(rot) > 0.5:   # Roblox 的 Rotation 顺时针、绕自己的中心转
                    cx, cy = x + w / 2, y + h / 2
                    rgbI = rgbI.rotate(-rot, resample=Image.BICUBIC, expand=True)
                    ov.alpha_composite(rgbI, (int(round(cx - rgbI.width / 2)), int(round(cy - rgbI.height / 2))))
                else:
                    ov.alpha_composite(rgbI, (int(round(x)), int(round(y))))
        elif it.get('img') and not it.get('tex') and (it.get('iT') or 0) < 0.99:
            a = int(160 * (1 - (it.get('iT') or 0)) * ga)
            d.rectangle(box, outline=rgb(it.get('ic')) + (a,), width=1)
        textGlow = None
        if it.get('st') and (it.get('stT') or 0) < 0.99 and it.get('text') and not it.get('stB'):
            # 字上的 UIStroke 在游戏里是贴着字形描一圈（这里当光晕画在字后面），不是方框
            textGlow = (rgb(it['st']), int(255 * (1 - (it.get('stT') or 0)) * ga), max(1, int(round(it.get('stW') or 1))))
        elif it.get('st') and (it.get('stT') or 0) < 0.99 and not rotbox:
            # Roblox 的 UIStroke（Border）往外描：框往外扩一个描边宽，圆角跟着加大
            a = int(255 * (1 - (it.get('stT') or 0)) * ga)
            sw = max(1, int(round(it.get('stW') or 1)))
            ob = [x - sw, y - sw, x + w + sw, y + h + sw]
            ow, oh = w + 2 * sw, h + 2 * sw
            sl = Image.new('RGBA', (W, H), (0, 0, 0, 0)) if it.get('stGrad') else None
            dd = ImageDraw.Draw(sl) if sl is not None else d
            if ob[2] - ob[0] > 0 and ob[3] - ob[1] > 0:
                if r > 0.5:
                    dd.rounded_rectangle(ob, radius=min(r + sw, ow / 2, oh / 2), outline=rgb(it['st']) + (a,), width=sw)
                else:
                    dd.rectangle(ob, outline=rgb(it['st']) + (a,), width=sw)
            if sl is not None:   # 描边上的 UIGradient：按描边外框铺透明度渐变
                m = grad_mask(ow, oh, it['stGrad'])
                full = Image.new('L', (W, H), 0)
                full.paste(m, (int(round(ob[0])), int(round(ob[1]))))
                sl.putalpha(ImageChops.multiply(sl.getchannel('A'), full))
                ov.alpha_composite(sl)
        t = it.get('text')
        if t and 'BuilderIcons' in (it.get('ff') or ''):   # 图标字体：名字合成一个字形
            if (it.get('tT') or 0) < 0.99:
                ts = it.get('ts') or 14
                f = icon_font(it.get('fw') in ('Bold', 'SemiBold', 'ExtraBold', 'Heavy'), ts)
                a = int(255 * (1 - (it.get('tT') or 0)) * ga)
                xa, ya = it.get('xa') or '', it.get('ya') or ''
                ix = x if 'Left' in xa else (x + w - ts if 'Right' in xa else x + (w - ts) / 2)
                iy = y if 'Top' in ya else (y + h - ts if 'Bottom' in ya else y + (h - ts) / 2)
                if f is not None and d.textlength(t, font=f, features=['liga']) < ts * 1.6:
                    if (it.get('tsT') if it.get('tsT') is not None else 1) < 0.99:
                        d.text((ix, iy), t, font=f, fill=(0, 0, 0, int(a * (1 - it['tsT']))), features=['liga'], stroke_width=1, stroke_fill=(0, 0, 0, int(a * (1 - it['tsT']))))
                    if abs(rot) > 0.5:
                        gi = Image.new('RGBA', (int(ts * 2), int(ts * 2)), (0, 0, 0, 0))
                        ImageDraw.Draw(gi).text((ts / 2, ts / 2), t, font=f, fill=rgb(it.get('tc')) + (a,), features=['liga'])
                        gi = gi.rotate(-rot, resample=Image.BICUBIC)
                        ov.alpha_composite(gi, (max(0, int(ix - ts / 2)), max(0, int(iy - ts / 2))))
                    elif it.get('grad') and it['grad'].get('en', True):   # 字上的 UIGradient（据点菱形的占领进度）：渐变铺满标签的框
                        gi = Image.new('L', (max(1, int(math.ceil(w))), max(1, int(math.ceil(h)))), 0)
                        ImageDraw.Draw(gi).text((ix - x, iy - y), t, font=f, fill=a, features=['liga'])
                        gi = ImageChops.multiply(gi, grad_mask(gi.size[0], gi.size[1], it['grad']))
                        gl = Image.new('RGBA', gi.size, rgb(it.get('tc')) + (0,))
                        if it['grad'].get('ck'):
                            gl = grad_fill(gi.size, rgb(it.get('tc')), it['grad']).convert('RGBA')
                        gl.putalpha(gi)
                        if x >= 0 and y >= 0 and x < W and y < H:
                            ov.alpha_composite(gl, (int(round(x)), int(round(y))))
                    else:
                        d.text((ix, iy), t, font=f, fill=rgb(it.get('tc')) + (a,), features=['liga'])
                else:
                    d.rectangle([ix + ts * 0.15, iy + ts * 0.15, ix + ts * 0.85, iy + ts * 0.85], outline=(255, 90, 80, a))
        elif t and (it.get('tT') or 0) < 0.99 and it.get('font'):
            ts = it.get('ts') or 14
            if it.get('scaled'):
                ts = max(8, min(h * 0.8, 40))
            a = int(255 * (1 - (it.get('tT') or 0)) * ga)
            runs_all = text_runs(it, ts, rgb(it.get('tc')))
            # 按行拆（\n）
            lines, cur = [], []
            for r in runs_all:
                parts = r[0].split('\n')
                for k, part in enumerate(parts):
                    if k > 0:
                        lines.append(cur)
                        cur = []
                    if part:
                        cur.append((part,) + r[1:])
            lines.append(cur)
            lh = ts * 1.15
            real = bool(real_face(it)) and not any(is_cjk(ch) for ch in t)   # 真字体、没有汉字：一行正好 TextSize 高，基线在 1900 / 2400 处
            if real:
                lh = ts
            if it.get('wrap'):   # TextWrapped：按宽折行（汉字逐字、拉丁字母按词），超出高度的截掉
                import re as _re
                wls = []
                for ln in lines:
                    now, nw = [], 0.0
                    for r in ln:
                        for tok in _re.findall(r'[A-Za-z0-9.,\-+%°]+|\s+|.', r[0]):
                            tw1 = runs_width(d, [(tok,) + r[1:]])
                            if now and nw + tw1 > w + 0.5 and not tok.isspace():
                                wls.append(now)
                                now, nw = [], 0.0
                            if not now and tok.isspace():
                                continue
                            now.append((tok,) + r[1:])
                            nw += tw1
                    wls.append(now)
                mx = max(1, int((h + 1) // lh))
                if len(wls) > mx:
                    wls = wls[:mx]
                    if it.get('trunc') and wls[-1]:
                        wls[-1] = wls[-1][:-1] + [('…',) + wls[-1][-1][1:]]
                lines = wls
            # 放不下截掉（TextTruncate.AtEnd：末尾「…」）
            if it.get('trunc') and len(lines) == 1 and lines[0] and runs_width(d, lines[0]) > w + 0.5:
                ln = [list(r) for r in lines[0]]
                ell = '…'
                while ln and runs_width(d, [tuple(r) for r in ln]) + d.textlength(ell, font=font(ts)) > w:
                    ln[-1][0] = ln[-1][0][:-1]
                    if not ln[-1][0]:
                        ln.pop()
                lines = [[tuple(r) for r in ln] + [(ell, font(ts), 1.0, 0, rgb(it.get('tc')))]]
            widths = [runs_width(d, ln) for ln in lines]
            th = lh * len(lines)
            ya = it.get('ya') or ''
            ty = y if 'Top' in ya else (y + h - th if 'Bottom' in ya else y + (h - th) / 2)
            outline = None
            if (it.get('tsT') if it.get('tsT') is not None else 1) < 0.99:
                outline = (0, 0, 0, int(255 * (1 - it.get('tsT')) * ga))
            # 转过角度的字（表盘上的数字、径向的刻度）：先画平的，再绕自己的中心转
            rsub, rx, ry = None, 0, 0
            if abs(rot) > 0.05:
                rs = int(math.ceil(max(w, h, max(widths or [0]), th) * 1.5)) + 8
                rx, ry = int(math.floor(x + w / 2 - rs / 2)), int(math.floor(y + h / 2 - rs / 2))
                rsub = Image.new('RGBA', (rs, rs), (0, 0, 0, 0))
            for k, ln in enumerate(lines):
                xa = it.get('xa') or ''
                tw = widths[k]
                if 'Left' in xa:
                    tx = x
                elif 'Right' in xa:
                    tx = x + w - tw
                else:
                    tx = x + (w - tw) / 2
                am, dm = font(ts).getmetrics()
                base = ty + k * lh + (lh - (am + dm)) / 2 + am
                if real:
                    base = ty + k * lh + ts * 1900 / 2400
                if rsub is not None:
                    draw_runs(rsub, ln, tx - rx, base - ry, a, outline)
                else:
                    draw_runs(ov, ln, tx, base, a, outline)
            if rsub is not None:
                rc = (x + w / 2 - rx, y + h / 2 - ry)
                rsub = rsub.rotate(-rot, resample=Image.BICUBIC, center=rc)
                cx0, cy0 = max(0, -rx), max(0, -ry)
                cx1, cy1 = min(rsub.width, W - rx), min(rsub.height, H - ry)
                if cx1 > cx0 and cy1 > cy0:
                    ov.alpha_composite(rsub.crop((cx0, cy0, cx1, cy1)), (rx + cx0, ry + cy0))
        elif t and (it.get('tT') or 0) < 0.99:
            ts = it.get('ts') or 14
            if it.get('scaled'):
                ts = max(8, min(h * 0.8, 40))
            f = font(ts)
            a = int(255 * (1 - (it.get('tT') or 0)) * ga)
            tc = rgb(it.get('tc')) + (a,)
            import re
            t = re.sub(r'<[^>]+>', '', t)   # RichText：去掉标签只画字
            lines = t.split('\n')
            lh = ts * 1.15
            tw = max(d.textlength(ln, font=f) for ln in lines)
            th = lh * len(lines)
            xa = it.get('xa') or ''
            if 'Left' in xa:
                tx = x
            elif 'Right' in xa:
                tx = x + w - tw
            else:
                tx = x + (w - tw) / 2
            ty = y + (h - th) / 2
            if textGlow:
                gl = Image.new('RGBA', (W, H), (0, 0, 0, 0))
                gd = ImageDraw.Draw(gl)
                for k, ln in enumerate(lines):
                    gd.text((tx, ty + k * lh), ln, font=f, fill=textGlow[0] + (textGlow[1],), stroke_width=textGlow[2], stroke_fill=textGlow[0] + (textGlow[1],))
                from PIL import ImageFilter
                ov.alpha_composite(gl.filter(ImageFilter.GaussianBlur(1.2)))
            for k, ln in enumerate(lines):
                d.text((tx + 1, ty + k * lh + 1), ln, font=f, fill=(0, 0, 0, int(a * 0.5)))
                d.text((tx, ty + k * lh), ln, font=f, fill=tc)
        clip = it.get('clip')
        if clip:
            m = Image.new('L', (W, H), 0)
            md = ImageDraw.Draw(m)
            cx0, cy0, cx1, cy1, cr = clip[0], clip[1], clip[2], clip[3], (clip[4] if len(clip) > 4 else 0)
            if cx1 > cx0 and cy1 > cy0:
                if cr and cr > 0.5:
                    md.rounded_rectangle([cx0, cy0, cx1, cy1], radius=min(cr, (cx1 - cx0) / 2, (cy1 - cy0) / 2), fill=255)
                else:
                    md.rectangle([cx0, cy0, cx1, cy1], fill=255)
            al = ov.getchannel('A')
            ov.putalpha(ImageChops.multiply(al, m))
        img = Image.alpha_composite(img, ov)
    if ss > 1 and __import__('os').environ.get('BIG') != '1':   # BIG=1：保留放大后的尺寸（给用户看的截图要清楚：字、线按倍数画，不是把小图放大）
        img = img.resize((W0, H0), Image.LANCZOS)
    img.convert('RGB').save(out)
    print('写到', out, '元素', len(items))


main()
