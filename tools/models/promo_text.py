# 宣传图加字（promo_lineup.py 渲的图 → 成品）：左上大标题「全面大战场」+ 英文名，底下一条暗带写载具数；四角压暗一点
#   python3 -I tools/models/promo_text.py <渲好的.png> <输出.png> [ground=49] [heli=21] [jet=25]
#   字体：文泉驿正黑（系统自带）；配色只用白、暖金、暗褐（界面不用蓝色的规矩，宣传图照样）
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

args = [a for a in sys.argv[1:] if '=' not in a]
opt = dict(a.split('=', 1) for a in sys.argv[1:] if '=' in a)
src, out = args[0], args[1]
NG, NH, NJ = int(opt.get('ground', 49)), int(opt.get('heli', 21)), int(opt.get('jet', 25))
FONT = '/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc'

im = Image.open(src).convert('RGB')
W, H = im.size
k = W / 2560

# 四角压暗（暗角）
vig = Image.new('L', (W, H), 0)
d = ImageDraw.Draw(vig)
d.ellipse((-W * 0.25, -H * 0.35, W * 1.25, H * 1.35), fill=255)
vig = vig.filter(ImageFilter.GaussianBlur(220 * k))
dark = Image.new('RGB', (W, H), (18, 12, 6))
im = Image.composite(im, dark, vig.point(lambda v: int(90 + v * 165 / 255)))

# 底下一条渐暗的带子
band = Image.new('L', (W, H), 0)
bd = ImageDraw.Draw(band)
for y in range(int(H * 0.82), H):
    bd.line([(0, y), (W, y)], fill=int(200 * (y - H * 0.82) / (H * 0.18)))
im = Image.composite(Image.new('RGB', (W, H), (14, 10, 6)), im, band)

GOLD = (242, 193, 78)
WHITE = (250, 246, 236)


def text(draw, xy, s, size, fill, spacing=0, anchor='la'):
    f = ImageFont.truetype(FONT, int(size * k))
    if spacing:
        x, y = xy
        for ch in s:
            draw.text((x, y), ch, font=f, fill=fill, anchor=anchor)
            x += draw.textlength(ch, font=f) + spacing * k
        return x
    draw.text(xy, s, font=f, fill=fill, anchor=anchor)
    return xy[0] + draw.textlength(s, font=f)


# 标题：正上方天空里（飞机编队在它下面），居中
def centered(draw, y, s_, size, fill, spacing):
    f = ImageFont.truetype(FONT, int(size * k))
    w = sum(draw.textlength(ch, font=f) for ch in s_) + spacing * k * (len(s_) - 1)
    return text(draw, ((W - w) / 2, y), s_, size, fill, spacing=spacing), (W - w) / 2, w


Y0 = 46 * k
sh = Image.new('L', (W, H), 0)
sd = ImageDraw.Draw(sh)
centered(sd, Y0 + 6 * k, '全面大战场', 150, 255, 18)
centered(sd, Y0 + 186 * k, 'ISLAND  ASSAULT', 44, 255, 12)
sh = sh.filter(ImageFilter.GaussianBlur(12 * k))
im = Image.composite(Image.new('RGB', (W, H), (10, 6, 2)), im, sh.point(lambda v: int(v * 0.7)))
dr = ImageDraw.Draw(im)
_, tx, tw0 = centered(dr, Y0, '全面大战场', 150, WHITE, 18)
dr.rectangle(((W - 110 * k) / 2, Y0 + 170 * k, (W + 110 * k) / 2, Y0 + 177 * k), fill=GOLD)   # 一道金色短横
centered(dr, Y0 + 186 * k, 'ISLAND  ASSAULT', 44, (222, 146, 38), 12)

# 底下一行：载具数
line = '%d 款地面载具    ·    %d 款直升机    ·    %d 款固定翼战机' % (NG, NH, NJ)
f = ImageFont.truetype(FONT, int(52 * k))
tw = dr.textlength(line, font=f)
dr.text(((W - tw) / 2, H - 112 * k), line, font=f, fill=WHITE)
f2 = ImageFont.truetype(FONT, int(30 * k))
sub = '%d 款载具全部可驾驶  ·  同一张战场' % (NG + NH + NJ)
tw2 = dr.textlength(sub, font=f2)
dr.text(((W - tw2) / 2, H - 46 * k), sub, font=f2, fill=GOLD)
im.save(out, quality=95)
print('写好了', out, im.size)
