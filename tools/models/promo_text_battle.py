# 交战海报加字（promo_battle.py 渲的图 → 成品）：左下大标题、英文名、一句口号；底下压暗一点好放字
#   python3 -I tools/models/promo_text_battle.py <渲好的.png> <输出.png>
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

src, out = sys.argv[1], sys.argv[2]
FONT = '/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc'
im = Image.open(src).convert('RGB')
W, H = im.size
k = W / 2560
GOLD, WHITE = (242, 178, 64), (252, 246, 236)

band = Image.new('L', (W, H), 0)
bd = ImageDraw.Draw(band)
for y in range(int(H * 0.6), H):
    bd.line([(0, y), (W, y)], fill=int(170 * ((y - H * 0.6) / (H * 0.4)) ** 1.4))
im = Image.composite(Image.new('RGB', (W, H), (16, 9, 4)), im, band)


def spaced(d, xy, s, size, fill, sp):
    f = ImageFont.truetype(FONT, int(size * k))
    x, y = xy
    for ch in s:
        d.text((x, y), ch, font=f, fill=fill)
        x += d.textlength(ch, font=f) + sp * k
    return x


X, Y = 130 * k, H - 470 * k
sh = Image.new('L', (W, H), 0)
sd = ImageDraw.Draw(sh)
spaced(sd, (X + 8 * k, Y + 10 * k), '全面大战场', 210, 255, 16)
sh = sh.filter(ImageFilter.GaussianBlur(16 * k))
im = Image.composite(Image.new('RGB', (W, H), (8, 4, 0)), im, sh.point(lambda v: int(v * 0.8)))
d = ImageDraw.Draw(im)
spaced(d, (X, Y), '全面大战场', 210, WHITE, 16)
d.rectangle((X, Y + 258 * k, X + 140 * k, Y + 268 * k), fill=GOLD)
spaced(d, (X, Y + 292 * k), 'ISLAND  ASSAULT', 56, GOLD, 12)
spaced(d, (X, Y + 372 * k), '坦克  ·  直升机  ·  战机   陆空同场，一触即发', 40, WHITE, 4)
im.save(out)
print('写好了', out, im.size)
