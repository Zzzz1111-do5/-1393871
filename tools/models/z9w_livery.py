# 直-9W 的涂装（12-01）：helijah 的 AS365 海豚原模型是法国海军的涂装（灰蓝底、橙色尾翼和平尾、机身两侧红白蓝斜条 +「MARINE」+ 法国机徽、尾号 17）——
#   斜条、字、机徽、尾号、橙色都抹成底色，底色整体换成陆航的橄榄绿（按亮度比例，保留蒙皮接缝和明暗），机徽的位置画红五星（黄边）；
#   右边一列的金属、橡胶小贴图和机轮不动。写一个换了贴图的 GLB，再给 sf_air.py 转
#   python3 -I tools/models/z9w_livery.py <下载的 .glb> <输出 .glb> [预览 .png]
import io, json, struct, sys, math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

src, dst = sys.argv[1], sys.argv[2]
prev = sys.argv[3] if len(sys.argv) > 3 else None
b = open(src, 'rb').read()
n = struct.unpack('<I', b[12:16])[0]
J = json.loads(b[20:20 + n])
off = 20 + n
ln = struct.unpack('<I', b[off:off + 4])[0]
BIN = b[off + 8: off + 8 + ln]
views = [BIN[v.get('byteOffset', 0): v.get('byteOffset', 0) + v['byteLength']] for v in J['bufferViews']]

# 机身那张（材质 DefaultWhite_texture.png 用的）
tex_i = None
for m in J['materials']:
    if m.get('name') == 'DefaultWhite_texture.png':
        t = m['pbrMetallicRoughness']['baseColorTexture']['index']
        tex_i = J['textures'][t]['source']
img_v = J['images'][tex_i]['bufferView']
im = Image.open(io.BytesIO(views[img_v])).convert('RGB')
W, H = im.size
A = np.asarray(im).astype(np.float32)
R, G, B = A[..., 0], A[..., 1], A[..., 2]
lum = 0.299 * R + 0.587 * G + 0.114 * B
yy, xx = np.mgrid[0:H, 0:W] / np.array([H, W], dtype=np.float32)[:, None, None]
keep = ((xx > 0.87) & (yy < 0.62)) | ((xx > 0.84) & (xx < 0.98) & (yy > 0.63) & (yy < 0.78))   # 右边一列小贴图、机轮
base = np.median(A[int(0.05 * H):int(0.12 * H), int(0.02 * W):int(0.3 * W)].reshape(-1, 3), 0)
Lb = 0.299 * base[0] + 0.587 * base[1] + 0.114 * base[2]
sat = A.max(-1) - A.min(-1)
mark = (sat > 60) | (lum > Lb + 70)                  # 橙色、红白蓝、白字、机徽
mark |= (yy > 0.94)                                  # 最下面的署名字（贴图边上，不贴到模型上）
# 尾号「17」两处（深色的字）
for (cx, cy) in ((0.068, 0.745), (0.905, 0.895)):
    box = (np.abs(xx - cx) < 0.03) & (np.abs(yy - cy) < 0.025) & (lum < Lb - 25)
    mark |= box
mark &= ~keep
m = Image.fromarray((mark * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(5))
mark = (np.asarray(m) > 0) & ~keep
# 抹成底色（带一点原来的明暗起伏：周围 9 像素的中值亮度，抹掉的地方用底色亮度）
L2 = np.where(mark, Lb, lum)
OLIVE = np.array([84.0, 96.0, 70.0])
k = np.clip(L2 / Lb, 0.35, 1.6)[..., None]
out = np.clip(OLIVE * k, 0, 255)
out = np.where(keep[..., None], A, out)
img = Image.fromarray(out.astype(np.uint8))
# 红五星（黄边）：原来机徽的位置，两边各一个
d = ImageDraw.Draw(img)
def star(cx, cy, r, col):
    pts = []
    for i in range(10):
        a = -math.pi / 2 + i * math.pi / 5
        rr = r if i % 2 == 0 else r * 0.40
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    d.polygon(pts, fill=col)
for (fx, fy) in ((0.397, 0.664), (0.602, 0.820)):
    cx, cy = fx * W, fy * H
    star(cx, cy, 0.030 * W, (236, 196, 40))
    star(cx, cy, 0.024 * W, (196, 26, 22))
buf = io.BytesIO()
img.save(buf, 'PNG', optimize=True)
views[img_v] = buf.getvalue()
if prev:
    img.resize((768, 768)).save(prev)
# 重写 BIN：各段按 4 字节对齐接起来
nb = bytearray()
for i, v in enumerate(J['bufferViews']):
    while len(nb) % 4:
        nb.append(0)
    v['byteOffset'] = len(nb)
    v['byteLength'] = len(views[i])
    nb.extend(views[i])
while len(nb) % 4:
    nb.append(0)
J['buffers'][0]['byteLength'] = len(nb)
js = json.dumps(J, separators=(',', ':')).encode()
while len(js) % 4:
    js += b' '
out_b = struct.pack('<III', 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(nb)) + struct.pack('<II', len(js), 0x4E4F534A) + js + struct.pack('<II', len(nb), 0x004E4942) + bytes(nb)
open(dst, 'wb').write(out_b)
print('写好了', dst, '底色', base.round(), '抹掉', int(mark.sum()), '像素')
