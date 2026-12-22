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
NAMES = ['wAam', 'wAgm', 'wRkt', 'wBomb', 'wFlare', 'mg',
         'fRadar', 'fPod', 'fDrop', 'fFollow', 'fHover', 'fPlow']   # 后六张：功能格（12-03 用户「把另一个ai做的图标给3d化」）
GRAY = ['wAam', 'wAgm', 'wRkt', 'wBomb', 'wFlare', 'mg']   # 打光了换去色的那张：图集里另放一份 <名字>_g
# 后来加的图标放第二张图集（models/ui/actpics2.glb，N_uiact1__Body）：第一张（actpics.glb）一个像素都不动——
#   已经导入过第一张的不用重导，原来的图标照常；没导入第二张的，新图标现解（解不了退回线条剪影）
NAMES2 = ['fLaser']   # 12-04：激光照射器
# 第三张图集（models/ui/actpics3.glb，N_uiact2__Body，512 × 512）：改装树的图标（12-04 用户「每一个坦克的改造都开一个科技树」，ModTree.lua）
NAMES3 = ['mTracks', 'mTires', 'mSusp', 'mBrake', 'mFilter', 'mTrans', 'mEngine', 'mCrew', 'mHdrive', 'mVdrive', 'mAdj', 'mEss', 'mNvd', 'mNvd2',
          'mLrf', 'mRf', 'mLws', 'mDozer', 'mAir', 'mUav', 'mNet', 'mKit']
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


# 图集（12-03）：上线的游戏 EditableImage 不一定能用（要实名 + 打开 API，客户端还有内存上限）——同 storepics.glb，
#   另拼一张 512 × 256 的图集写进 models/ui/actpics.glb（N_uiact0__Body，Studio「导入 3D」时贴图上传成普通图片，Imports.lua 收进
#   Imported.Scenery）：导入了就截图集，没导入照旧现解。每格 PX + 2 × PAD（四周外扩边缘色、透明）
sys.path.insert(0, HERE)
from uiatlas_glb import write_glb   # noqa: E402
PAD, SW, SH = 2, 512, 256


def bleed(a, n=4):
    """透明像素的颜色照最近的不透明邻居填（图集缩小采样时边上不混黑）"""
    a = a.copy()
    known = a[:, :, 3] >= 6
    for _ in range(n):
        acc = np.zeros(a.shape[:2] + (3,), np.float64)
        cnt = np.zeros(a.shape[:2], np.float64)
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            sh = np.roll(np.roll(a[:, :, :3].astype(np.float64), dy, 0), dx, 1)
            sk = np.roll(np.roll(known, dy, 0), dx, 1)
            acc += sh * sk[:, :, None]
            cnt += sk
        new = (~known) & (cnt > 0)
        a[new, :3] = (acc[new] / cnt[new][:, None]).astype(np.uint8)
        known = known | new
    return a


cells = []
lines = ['--!optimize 2',
         '-- 自动生成（tools/models/actionicons_pack.py），别手改：动作栏格子里的立体图标（12-02 用户「我不要这种图标」→「像战雷那样的立体弹」；',
         '--   12-03「把另一个ai做的图标给3d化」：功能格 fRadar 雷达、fPod 光电吊舱、fDrop 副油箱、fFollow 跟踪导弹、fHover 悬停、fPlow 扫雷犁）',
         '--   Blender 渲（tools/models/actionicons_blender.py）：灰白金属、斜 45°；编码同 AmmoPics（f = "r"），HudArt.lua G.actionPicOn 解；',
         '--   atlas[名字] = { x, y }：models/ui/actpics.glb 那张图集（N_uiact0__Body）里的左上角，宽高都是 size；<名字>_g 是去色那张；',
         '--   第三项写着 "uiact1" 的在第二张图集 models/ui/actpics2.glb（N_uiact1__Body，12-04 起后加的图标：fLaser 激光照射器）；',
         '--   写着 "uiact2" 的在第三张 models/ui/actpics3.glb（N_uiact2__Body）：改装树的图标（mTracks 履带、mEngine 发动机……，ModTree.lua）',
         'return { size = %d, sheet = "uiact0", pics = {' % PX]
cells2, cells3 = [], []
for nm in NAMES + NAMES2 + NAMES3:
    im = shrink(Image.open(os.path.join(SRC, nm + '.png')), PX)
    p, d = encode(im)
    lines.append('  %s = { w = %d, h = %d, f = "r", p = "%s", d = "%s" },' % (nm, PX, PX, p, d))
    arr = np.asarray(im).copy()
    if nm in NAMES2:
        cells2.append((nm, arr))
        continue
    if nm in NAMES3:
        cells3.append((nm, arr))
        continue
    cells.append((nm, arr))
    if nm in GRAY:
        g = arr.copy()
        lum = (g[:, :, 0] * 0.299 + g[:, :, 1] * 0.587 + g[:, :, 2] * 0.114 + 0.5).astype(np.uint8)
        g[:, :, 0] = g[:, :, 1] = g[:, :, 2] = lum
        cells.append((nm + '_g', g))
lines.append('}, atlas = {')
sheet = np.zeros((SH, SW, 4), np.uint8)
cell = PX + 2 * PAD
x = y = 0
where = {}
for nm, arr in cells:
    if x + cell > SW:
        x, y = 0, y + cell
    if y + cell > SH:
        raise SystemExit('图集放不下了：%d 张' % len(cells))
    padded = np.pad(bleed(arr), ((PAD, PAD), (PAD, PAD), (0, 0)), mode='edge')
    padded[:PAD, :, 3] = 0
    padded[-PAD:, :, 3] = 0
    padded[:, :PAD, 3] = 0
    padded[:, -PAD:, 3] = 0
    sheet[y:y + cell, x:x + cell] = padded
    where[nm] = (x + PAD, y + PAD)
    x += cell
for nm, _ in cells:
    lines.append('  %s = { %d, %d },' % (nm, where[nm][0], where[nm][1]))
# 第二张图集（256 × 128）：第三项是图集的名字
SW2, SH2 = 256, 128
sheet2 = np.zeros((SH2, SW2, 4), np.uint8)
x = y = 0
for nm, arr in cells2:
    if x + cell > SW2:
        x, y = 0, y + cell
    if y + cell > SH2:
        raise SystemExit('第二张图集放不下了：%d 张' % len(cells2))
    padded = np.pad(bleed(arr), ((PAD, PAD), (PAD, PAD), (0, 0)), mode='edge')
    padded[:PAD, :, 3] = 0
    padded[-PAD:, :, 3] = 0
    padded[:, :PAD, 3] = 0
    padded[:, -PAD:, 3] = 0
    sheet2[y:y + cell, x:x + cell] = padded
    lines.append('  %s = { %d, %d, "uiact1" },' % (nm, x + PAD, y + PAD))
    x += cell
# 第三张图集（512 × 512）：改装树的图标
SW3, SH3 = 512, 512
sheet3 = np.zeros((SH3, SW3, 4), np.uint8)
x = y = 0
for nm, arr in cells3:
    if x + cell > SW3:
        x, y = 0, y + cell
    if y + cell > SH3:
        raise SystemExit('第三张图集放不下了：%d 张' % len(cells3))
    padded = np.pad(bleed(arr), ((PAD, PAD), (PAD, PAD), (0, 0)), mode='edge')
    padded[:PAD, :, 3] = 0
    padded[-PAD:, :, 3] = 0
    padded[:, :PAD, 3] = 0
    padded[:, -PAD:, 3] = 0
    sheet3[y:y + cell, x:x + cell] = padded
    lines.append('  %s = { %d, %d, "uiact2" },' % (nm, x + PAD, y + PAD))
    x += cell
lines.append('} }')
open(OUT, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
glb = os.path.normpath(os.path.join(HERE, '..', '..', 'models', 'ui', 'actpics.glb'))
if OPT.get('sheet1') == '1':   # 第一张只在明说要重写时才写（平时不动：导入过的人不用重导）
    write_glb(sheet, glb, 'uiact0', 'tools/models/actionicons_pack.py')
glb2 = os.path.normpath(os.path.join(HERE, '..', '..', 'models', 'ui', 'actpics2.glb'))
write_glb(sheet2, glb2, 'uiact1', 'tools/models/actionicons_pack.py')
glb3 = os.path.normpath(os.path.join(HERE, '..', '..', 'models', 'ui', 'actpics3.glb'))
write_glb(sheet3, glb3, 'uiact2', 'tools/models/actionicons_pack.py')
print('第三张', glb3, os.path.getsize(glb3), '字节（%d 张）' % len(cells3))
print('写好了', OUT, os.path.getsize(OUT), '字节；图集', glb, os.path.getsize(glb), '字节（%d 张）；第二张' % len(cells), glb2, os.path.getsize(glb2), '字节（%d 张）' % len(cells2))
