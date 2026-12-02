# 飞机动作栏的立体弹图标打包（tools/models/actionicons_blender.py 渲的 <名字>.png → src/ReplicatedStorage/ActionPics.lua）
#   python3 -I tools/models/actionicons_pack.py <渲染目录> [px=72] [colors=200]
#   每张缩到 px × px（格子里显示约 34～40 像素，2 倍图），先预乘再缩（边上不起黑边）；每张自己的调色板（带透明度），
#   编码同 AmmoPics（f = "r"）：0 + 个数 = 一串透明，255 + 个数 = 上一个像素再重复几个，别的字节 = 调色板第几色（从 1 起）；
#   HudArt.lua 的 picPixels 解
import base64, os, sys
import numpy as np
from PIL import Image

SRC = sys.argv[1]
OPT = dict(a.split('=', 1) for a in sys.argv[2:] if '=' in a)
PX = int(OPT.get('px', 72))
COLORS = int(OPT.get('colors', 200))
NAMES = ['wAam', 'wAgm', 'wRkt', 'wBomb', 'wFlare', 'mg']
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, '..', '..', 'src', 'ReplicatedStorage', 'ActionPics.lua'))


def shrink(im, n):
    a = np.asarray(im.convert('RGBa').resize((n, n), Image.LANCZOS)).astype(np.float64)
    al = a[:, :, 3:4]
    rgb = np.where(al > 0, a[:, :, :3] * 255.0 / np.maximum(al, 1), 0)
    return Image.fromarray(np.dstack([rgb, al]).clip(0, 255).astype(np.uint8), 'RGBA')


def encode(im):
    q = im.quantize(colors=COLORS, method=Image.Quantize.FASTOCTREE)
    pal = q.getpalette(rawmode='RGBA')[:COLORS * 4]
    idx = np.asarray(q)
    alpha = np.asarray(im)[:, :, 3]
    out = bytearray()
    flat = idx.flatten()
    af = alpha.flatten()
    i, n = 0, len(flat)
    prev = None
    while i < n:
        if af[i] < 6:
            j = i
            while j < n and af[j] < 6 and j - i < 255:
                j += 1
            out += bytes((0, j - i))
            i = j
            prev = None
            continue
        c = int(flat[i]) + 1
        if prev == c:
            j = i
            while j < n and af[j] >= 6 and int(flat[j]) + 1 == c and j - i < 255:
                j += 1
            out += bytes((255, j - i))
            i = j
            continue
        out.append(c)
        prev = c
        i += 1
    return base64.b64encode(bytes(pal)).decode(), base64.b64encode(bytes(out)).decode()


lines = ['--!optimize 2',
         '-- 自动生成（tools/models/actionicons_pack.py），别手改：飞机动作栏格子里的立体弹图标（12-02 用户「我不要这种图标」→「像战雷那样的立体弹」）',
         '--   Blender 渲（tools/models/actionicons_blender.py）：灰白金属、斜 45°；编码同 AmmoPics（f = "r"），HudArt.lua G.actionPicOn 解',
         'return { pics = {']
for nm in NAMES:
    im = shrink(Image.open(os.path.join(SRC, nm + '.png')), PX)
    p, d = encode(im)
    lines.append('  %s = { w = %d, h = %d, f = "r", p = "%s", d = "%s" },' % (nm, PX, PX, p, d))
lines.append('} }')
open(OUT, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
print('写好了', OUT, os.path.getsize(OUT), '字节')
