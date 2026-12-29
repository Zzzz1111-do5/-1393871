# 弹药栏写实弹种图打包（用户 11-27「我需要你完全按照战雷的风格去做设计 而不是这种卡通风格……更拟真」）：
#   tools/models/ammopics_blender.py 渲的 <名字>.png（显示尺寸的 8 倍，透明背景）+ meta.json
#   → 打两套：显示尺寸的 2 倍（pics）、1 倍（pics1）——游戏里按格子实际有几个像素选（WtTank：低分屏的小格子用 1 倍，
#     免得 2 倍图缩 2.4 倍时细杆断线、字成噪点；1080p、Retina 用 2 倍），都从 8 倍原图直接缩（先预乘再缩：边上不起黑边）；
#   → 透明边外扩（11-27 美术审查）：量化之前把边缘的颜色往透明区外扩 BLEED 圈（透明度还是 0），
#     解码（HudArt.lua picDecode）时透明像素也写这个颜色、不写黑——游戏里图缩小显示时双线性插值不会把边混暗（浅色弹托在亮地面上一圈黑边）；
#   → 每张自己的调色板（带透明度；2 倍那套 254 色、1 倍那套 COLORS1 色），透明像素连成串只记个数（同 vehpics.py 的编码，HudArt.lua 共用一套解法）；
#     外扩的那几圈当普通像素记（调色板里透明度 0 的颜色，单独一小份：不跟看得见的颜色混着量化）；
#     比车图多一种码：255 + 个数 = 上一个像素再重复几个（f = "r"）——横放的弹顺着弹轴一行几乎同色，两套图加起来比只打一套 2 倍图的原来还小
#   → 不再整张降饱和（原来统一降一成，黄铜被洗成土黄）：非金属在 Blender 材质里降，金属不降
#   → 带药筒伸出图外的那几张记在 fade 表里——左边 16 像素（1 倍）「先压暗、后透明」由弹药栏的 UIGradient 做（烤进图里的话 255 色放不下
#     一整段透明度渐变，会一道一道的）
#   → 1 倍那套不写模板字（11-27 美术审查第二轮：720p / 768p 下字高约 2.5 像素，成了 1 像素的竖点）：渲染脚本给有字的另出一张
#     <名字>_nt.png（不带字），1 倍那套从它缩；meta 里 extra 的（125 穿甲弹的装填形态，留给配弹界面）不打包
#   → src/ReplicatedStorage/AmmoPics.lua
#   python3 -I tools/models/ammopics.py <渲染目录> [colors1=96] [bleed=2]
#   python3 -I tools/models/ammopics.py alias          不重新渲：只把「弹 → 图」那张表重写（并上 WtShells.lua 里新加的弹借的图）
#   python3 -I tools/models/ammopics.py <渲染目录> merge  只把这个目录里渲的几张并进现有的 AmmoPics.lua（同名的换掉；别的图、渐隐表照旧）
#   型号 → 图：ammo 按 Ballistics.AMMO 的键（弹种）、w 按 VehDefs.W 的键（机枪、机炮、导弹……）、tool 按弹药栏的工具格
import base64, json, os, re, sys
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
DST = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'AmmoPics.lua')


def shell_pics():
    """WtShells.lua（tools/wt/modtrees.py 生成：每辆车的弹药照战雷）里的弹 → 借哪张图"""
    path = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'WtShells.lua')
    if not os.path.exists(path):
        return {}
    txt = open(path, encoding='utf-8').read()
    m = re.search(r'\nS\.PIC = \{(.*?)\n\}', txt, flags=re.S)
    return dict(re.findall(r'(\w+) = "(\w+)"', m.group(1))) if m else {}


def alias_only():
    """python3 -I tools/models/ammopics.py alias：不动图，只把 AmmoPics.lua 里「弹 → 图」那一行重写（原来的 + WtShells.PIC 里借的）"""
    txt = open(DST, encoding='utf-8').read()
    names = set(re.findall(r'\n    (\w+) = \{ w = ', txt.split('\n  pics1 = {')[0]))
    m = re.search(r'\n  ammo = \{ (.*?) \},\n', txt)
    cur = dict(re.findall(r'(\w+) = "(\w+)"', m.group(1)))
    add = {k: v for k, v in shell_pics().items() if v in names}
    miss = sorted(k for k, v in shell_pics().items() if v not in names)
    cur.update(add)
    line = '\n  ammo = { ' + ', '.join('%s = "%s"' % kv for kv in sorted(cur.items())) + ' },\n'
    txt = txt[:m.start()] + line + txt[m.end():]
    open(DST, 'w', encoding='utf-8').write(txt)
    print('弹 → 图：%d 条（其中借图 %d 条）' % (len(cur), len(add)))
    if miss:
        print('图不存在的：', ', '.join(miss))


if len(sys.argv) > 1 and sys.argv[1] == 'alias':
    alias_only()
    sys.exit(0)
SRC = sys.argv[1]
OPT = dict(a.split('=', 1) for a in sys.argv[2:] if '=' in a)
MERGE = 'merge' in sys.argv[2:]   # 只并入这次渲的几张（见下面）
COLORS2 = int(OPT.get('colors2', 254))   # 2 倍那套每张几色（≤ 254：255 留给「重复上一色」）
COLORS1 = int(OPT.get('colors1', 96))    # 1 倍那套：图小，色数少一些（调色板也是数据）
BLEED = int(OPT.get('bleed', 2))         # 透明边外扩几圈
A_MIN = 6                                # 不透明度低于这个当全透明

meta = json.load(open(os.path.join(SRC, 'meta.json'), encoding='utf-8'))
TOOLS = ('smoke', 'fix', 'ext', 'bino', 'arty', 'scout')
# 武器格借同类弹图的（ac30aa：2A42 / 2A38 都打 30×165；其余原来是生成以后手加进 AmmoPics.lua 的，12-02 合并时收进来，重新生成不丢）
W_ALIAS = {'ac25q': 'ac25', 'ac2a42': 'ac30', 'ac30aa': 'ac30', 'ac30fk': 'ac30', 'ac30x2': 'ac30', 'ag30': 'ac30', 'ataka': 'kornet',
           'bofors40': 'ac35', 'hj73c': 'konkurs', 'hj73c4': 'konkurs', 'milan': 'konkurs', 'pkt': 'coax', 'rh202': 'ac25', 'rkt9': 'mlrs',
           'sadats': 's57e6', 'saim120': 's57e6', 'sfim92': 's9m31', 'sfk1000': 's57e6', 'shq17': 's57e6', 'sqw2': 's9m31', 'zpt99': 'ac30',
           # 12-04 用户「部分载具再游戏里的武器选项栏图标是2d的」：一排里有一格没图整排退回剪影——这几件武器原来没有图（tools/mock/barpics.lua 查出来的），
           #   先借最接近的：M242 / M919 弹带、25 毫米转管炮借 25 毫米机炮弹；陶式基型借陶 2；FB-10 借近程防空弹；
           #   红箭-73 是「婴儿」的仿制型，借「婴儿」（73C 原来借的「竞技」，一起改过来）
           'm242': 'ac25', 'm242m919': 'ac25', 'ac25g': 'ac25', 'tow1': 'tow2', 'sfb10': 's9m31', 'hj73': 'malyutka',
           # 12-09 第七十四包：爱国者的 GEM-T 借大型地空弹（57E6）那张
           'spac2': 's57e6'}
W_ALIAS['hj73c'] = W_ALIAS['hj73c4'] = 'malyutka'
# 没有单独渲图、借同类弹的图的弹种（原来是生成以后手加进 AmmoPics.lua 的，重新生成会丢——收在这里）：
#   30 毫米各弹借 ac30；120 毫米迫击炮弹借 kornet；XM578 借 M392（同是 105 脱壳穿甲）；BR-412 / BR-365 借 BR-412D、BR-365P 借 DM13、O-365 借 OF-412；
#   12-02 平衡新加的 DM43（豹 2A5）借 DM33、10 式穿甲弹借 DM53（同是 120 尾翼稳定脱壳穿甲弹）
AMMO_ALIAS = {'b30def': 'ac30', 'b30hei': 'ac30', 'b30apt': 'ac30', 'b30heipd': 'ac30', 'b30apds': 'ac30', 'm120': 'kornet', 'm120f': 'kornet',
              'xm578': 'm392', 'br412': 'br412d', 'br365': 'br412d', 'br365p': 'dm13', 'o365': 'of412', 'dm43': 'dm33', 't10ap': 'dm53',
              # 12-04（同上）：没有单独渲图的穿甲弹先借同口径同一家的——M829 / A1 / A2 / A4 借 M829A3，M774 / M735 借 M833（105 毫米），
              #   120 毫米 DM13 借 DM33，DTW-125 I / II 借 DTC10-125。弹托颜色、杆长和真弹有出入（M829 / A1 是铝弹托），按型号单独渲是后面的事
              'm829': 'm829a3', 'm829a1': 'm829a3', 'm829a2': 'm829a3', 'm829a4': 'm829a3', 'm774': 'm833', 'm735': 'm833',
              'dm13l44': 'dm33', 'dtw125': 'dtc10', 'dtw125b': 'dtc10',
              # 12-28：2A42 弹带里的单发（弹带格子用 ac30 那张，这几个键只在弹药表里出现）
              'ubr6': 'ac30', 'ubr8': 'ac30', 'uof8': 'ac30', 'uor6': 'ac30', 'uof8pd': 'ac30'}


def keys_of(path, pat):
    txt = open(os.path.join(ROOT, path), encoding='utf-8').read()
    return set(re.findall(pat, txt))


AMMO_KEYS = keys_of('src/ReplicatedStorage/Ballistics.lua', r'\n  (\w+) = \{ cls = ')
W_KEYS = keys_of('src/ReplicatedStorage/VehDefs.lua', r'\n  (\w+) = \{ kind = ')


def shrink(im, W, H):
    """预乘以后再缩（边上不起黑边）→ numpy RGBA（不预乘）"""
    a = np.asarray(im.convert('RGBa').resize((W, H), Image.LANCZOS)).astype(np.float64)
    al = a[:, :, 3:4]
    rgb = np.where(al > 0, a[:, :, :3] * 255.0 / np.maximum(al, 1), 0)
    return np.dstack([rgb, al]).clip(0, 255)


def bleed(arr, n):
    """透明区外扩 n 圈：每圈把还没颜色的透明像素填成四邻里已有颜色的平均（不透明度不动，还是 0）；返回 (图, 外扩到的像素)"""
    H, W = arr.shape[:2]
    have = arr[:, :, 3] >= A_MIN
    rgb = arr[:, :, :3].copy()
    grown = np.zeros((H, W), bool)
    for _ in range(n):
        acc = np.zeros((H, W, 3))
        cnt = np.zeros((H, W))
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            src = np.zeros((H, W), bool)
            col = np.zeros((H, W, 3))
            ys0, ys1 = max(0, dy), H + min(0, dy)
            xs0, xs1 = max(0, dx), W + min(0, dx)
            src[ys0 - dy:ys1 - dy, xs0 - dx:xs1 - dx] = have[ys0:ys1, xs0:xs1]
            col[ys0 - dy:ys1 - dy, xs0 - dx:xs1 - dx] = rgb[ys0:ys1, xs0:xs1]
            acc += col * src[:, :, None]
            cnt += src
        new = (~have) & (cnt > 0)
        rgb[new] = acc[new] / cnt[new][:, None]
        have = have | new
        grown |= new
    out = arr.copy()
    out[:, :, :3] = np.where(grown[:, :, None], rgb, arr[:, :, :3])
    return out, grown


def quant(px, colors, mode):
    """一串像素（N × 3 / 4）量化成 ≤ colors 色：返回（调色板 [(r, g, b, a)…]，每个像素的色号）"""
    n = len(px)
    if n == 0:
        return [], np.zeros(0, int)
    im = Image.fromarray(px.reshape(1, n, -1).astype('uint8'), mode)
    q = im.quantize(colors=max(1, min(colors, n)), method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE)
    idx = np.asarray(q).reshape(-1).astype(int)
    raw = q.getpalette(rawmode='RGBA' if mode == 'RGBA' else 'RGB')
    step = 4 if mode == 'RGBA' else 3
    used = int(idx.max()) + 1
    pal = [tuple(raw[i * step:i * step + step]) + (() if step == 4 else (0,)) for i in range(used)]
    return pal, idx


def encode(arr, colors):
    """看得见的像素（不透明度 ≥ A_MIN）一份调色板；外扩出来的透明像素另一小份（透明度 0 的颜色，两份不混：
       混在一起量化的话，一色里既有不透明的又有透明的，平均出来半透明，边上会起一圈虚影）"""
    H, W = arr.shape[:2]
    vis = arr[:, :, 3] >= A_MIN
    arr, grown = bleed(arr, BLEED) if BLEED > 0 else (arr, np.zeros((H, W), bool))
    keep = vis | grown
    flat = arr.reshape(-1, 4).round().clip(0, 255)
    visf, grownf, keepf = vis.reshape(-1), grown.reshape(-1), keep.reshape(-1)
    nb = min(32, max(4, colors // 8)) if grownf.any() else 0   # 外扩色：几十色足够（只在缩小插值时混进边上）
    pal_v, idx_v = quant(flat[visf], colors - nb, 'RGBA')
    pal_b, idx_b = quant(flat[grownf][:, :3], nb, 'RGB') if nb else ([], np.zeros(0, int))
    pal = [c for e in pal_v for c in e] + [c for e in pal_b for c in e]
    idx = np.zeros(W * H, int)
    idx[visf] = idx_v
    idx[grownf] = idx_b + len(pal_v)
    out = bytearray()
    i, N = 0, W * H
    while i < N:
        if not keepf[i]:   # 一串透明的：0, 个数
            j = i
            while j < N and not keepf[j] and j - i < 255:
                j += 1
            out.extend((0, j - i))
            i = j
            continue
        out.append(int(idx[i]) + 1)
        j = i + 1          # 后面跟着同一色的：255, 再重复几个（≥ 2 个才值得）——横放的弹顺着弹轴一行一行几乎同色
        while j < N and keepf[j] and idx[j] == idx[i] and j - i - 1 < 255:
            j += 1
        if j - i - 1 >= 2:
            out.extend((255, j - i - 1))
            i = j
        else:
            i += 1
    return W, H, base64.b64encode(bytes(pal)).decode(), base64.b64encode(bytes(out)).decode()


pics2, pics1 = {}, {}
for name in sorted(meta):
    p = os.path.join(SRC, name + '.png')
    m = meta[name]
    if not os.path.exists(p) or m.get('extra'):   # extra：125 穿甲弹的装填形态（留给配弹界面），不进弹药栏
        continue
    im = Image.open(p).convert('RGBA')
    pics2[name] = encode(shrink(im, m['w'] * 2, m['h'] * 2), COLORS2)
    # 1 倍那套用不带模板字的那张（_nt.png）：1 倍下字只有 2.5 像素高，缩成 1 像素的竖点（11-27 美术审查第二轮）
    pnt = os.path.join(SRC, name + '_nt.png')
    im1 = Image.open(pnt).convert('RGBA') if (m.get('nt') and os.path.exists(pnt)) else im
    pics1[name] = encode(shrink(im1, m['w'], m['h']), COLORS1)
NEW = set(pics2)
if MERGE:   # 只把这次渲的几张并进现有的 AmmoPics.lua（12-11 第七十七包：单渲一张地狱火，原图目录不用整批留着）——
    #   别的图原样留着（同名的用新的），fade 照旧表、新渲的按自己的 meta
    old = open(DST, encoding='utf-8').read()
    PIC_RE = r'\n    (\w+) = \{ w = (\d+), h = (\d+), f = "r", p = "([^"]*)", d = "([^"]*)" \},'

    def old_block(tag):
        seg = old.split('\n  %s = {' % tag, 1)[1].split('\n  },', 1)[0]
        return {n: (int(w_), int(h_), p_, d_) for n, w_, h_, p_, d_ in re.findall(PIC_RE, seg)}
    o2, o1 = old_block('pics'), old_block('pics1')
    ofade = set(re.findall(r'(\w+) = true', re.search(r'\n  fade = \{(.*?)\},?\n', old).group(1)))
    pics2 = dict(sorted({**o2, **pics2}.items()))
    pics1 = dict(sorted({**o1, **pics1}.items()))
    print('并进现有的 %d 张：%s' % (len(o2), ', '.join(sorted(NEW))))
else:
    ofade = set()
AMMO_ALIAS = {**shell_pics(), **AMMO_ALIAS}   # WtShells.lua 里的弹（每辆车的弹药照战雷）借的图；上面手写的优先
AMMO_KEYS |= set(shell_pics())
ammo = {k: AMMO_ALIAS.get(k, k) for k in sorted(AMMO_KEYS) if AMMO_ALIAS.get(k, k) in pics2}
w = {k: W_ALIAS.get(k, k) for k in sorted(W_KEYS) if W_ALIAS.get(k, k) in pics2}
tool = {k: k for k in TOOLS if k in pics2}
fade = sorted(k for k in pics2 if (meta[k].get('cut') if k in NEW else k in ofade))
miss = sorted(k for k in AMMO_KEYS if AMMO_ALIAS.get(k, k) not in pics2)
L = ['--!optimize 2',   # 大表：Luau 优化级别（原来每次生成完手加，12-11 收进生成器）
     '-- 自动生成（tools/models/ammopics.py），别手改：弹药栏的写实弹种图（用户 11-27「我需要你完全按照战雷的风格去做设计 而不是这种卡通风格……更拟真」）——',
     '--   Blender 按真弹的结构建模、照实物涂装渲的（tools/models/ammopics_blender.py）：横放、弹头朝右、略俯 6° 偏 10°，同一口径的弹一个毫米 → 像素比例；',
     '--   两套：pics 显示尺寸的 2 倍、pics1 显示尺寸的 1 倍（弹药栏按格子实际几个像素选；1 倍那套不写模板字）；弹种 / 机枪格的图 92 × 40（格子 96 × 60 里 x 0～92、y 10～50）、工具格 56 × 40；',
     '--   透明像素里外扩了 %d 圈边缘色（调色板里透明度 0 的颜色）：解码时照写，图缩小显示时边上不混黑；' % BLEED,
     '--   fade：药筒（太长的导弹 / 火箭）伸出图外的那几张，弹药栏给它左边 16 像素加 UIGradient「先压暗、后透明」（不烤进图里：255 色放不下透明度渐变）',
     '--   重新生成：/opt/blender/blender -b --factory-startup -P tools/models/ammopics_blender.py -- <目录>',
     '--            python3 -I tools/models/ammopics.py <目录>',
     '--   pics[图] = { w, h, f = "r", p = 调色板（base64，每色 RGBA 4 字节，第 i 色是索引 i，≤ 254 色）, d = 像素（base64：0 后面一个字节 = 连续几个透明像素；',
     '--     255 后面一个字节 = 上一个像素再重复几个；否则 = 调色板第几色）}',
     '--   ammo：Ballistics.AMMO 的键 → 图；w：VehDefs.W 的键 → 图；tool：弹药栏工具格 → 图。客户端 HudArt.lua G.ammoPic 解成 EditableImage',
     'return {', '  scale = 2,', '  pics = {']
for name, (W, H, p, d) in pics2.items():
    L.append('    %s = { w = %d, h = %d, f = "r", p = "%s", d = "%s" },' % (name, W, H, p, d))
L.append('  },')
L.append('  pics1 = {')
for name, (W, H, p, d) in pics1.items():
    L.append('    %s = { w = %d, h = %d, f = "r", p = "%s", d = "%s" },' % (name, W, H, p, d))
L.append('  },')
for tb, dd in (('ammo', ammo), ('w', w), ('tool', tool)):
    L.append('  %s = { ' % tb + ', '.join('%s = "%s"' % kv for kv in sorted(dd.items())) + ' },')
L.append('  fade = { ' + ', '.join('%s = true' % k for k in fade) + ' },')
L.append('}')
dst = DST
open(dst, 'w', encoding='utf-8').write('\n'.join(L) + '\n')
sz2 = sum(len(p) + len(d) for (_, _, p, d) in pics2.values())
sz1 = sum(len(p) + len(d) for (_, _, p, d) in pics1.values())
print('%d 张图（弹种 %d、武器 %d、工具 %d）→ %s（%.1f KB：2 倍 %.1f KB、1 倍 %.1f KB）' % (
    len(pics2), len(ammo), len(w), len(tool), dst, os.path.getsize(dst) / 1024, sz2 / 1024, sz1 / 1024))
if miss:
    print('还没有图的弹种：', ', '.join(miss))
