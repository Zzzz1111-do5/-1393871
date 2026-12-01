# 已经转好的 GLB 按贴图用途缩小（12-01 OH-58D：13 种材质 × 颜色 / 法线 / 金属粗糙度 = 39 张 1024² 的图，一架小直升机光贴图 25 MB）：
#   颜色贴图（baseColorTexture）最长边缩到 base，法线、金属粗糙度、环境光遮蔽、自发光贴图缩到 aux——法线、粗糙度细节小，远看分不出来。
#   名字、材质、网格、块数都不变（Studio 重导这个文件就行）；同一张图两种用途都用的，按大的那个限。
#   python3 -I tools/models/texslim.py <输入 glb> <输出 glb> [base=1024] [aux=512]
import io, os, sys
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glbio   # noqa: E402

args = [a for a in sys.argv[1:] if '=' not in a]
opt = dict(a.split('=', 1) for a in sys.argv[1:] if '=' in a)
src, out = args[0], args[1]
BASE, AUX = int(opt.get('base', 1024)), int(opt.get('aux', 512))

J, BIN = glbio.read_glb(src)
lim = {}   # 图号 → 最长边上限


def tex_img(t):
    if not t or 'index' not in t:
        return None
    return J['textures'][t['index']].get('source')


for m in J.get('materials', []):
    pbr = m.get('pbrMetallicRoughness', {})
    for t, cap in ((pbr.get('baseColorTexture'), BASE), (pbr.get('metallicRoughnessTexture'), AUX), (m.get('normalTexture'), AUX),
                   (m.get('occlusionTexture'), AUX), (m.get('emissiveTexture'), AUX)):
        i = tex_img(t)
        if i is not None:
            lim[i] = max(lim.get(i, 0), cap)

new_bytes = {}   # bufferView 号 → 新的字节
before = after = 0
for i, im in enumerate(J.get('images', [])):
    bv = im.get('bufferView')
    if bv is None:
        continue
    v = J['bufferViews'][bv]
    raw = BIN[v.get('byteOffset', 0):v.get('byteOffset', 0) + v['byteLength']]
    before += len(raw)
    cap = lim.get(i, BASE)
    pic = Image.open(io.BytesIO(raw))
    if max(pic.size) <= cap:
        after += len(raw)
        continue
    k = cap / max(pic.size)
    small = pic.resize((max(1, round(pic.size[0] * k)), max(1, round(pic.size[1] * k))), Image.LANCZOS)
    buf = io.BytesIO()
    if im.get('mimeType') == 'image/jpeg':
        small.convert('RGB').save(buf, 'JPEG', quality=90)
    else:
        small.save(buf, 'PNG', optimize=True)
    new_bytes[bv] = buf.getvalue()
    after += len(buf.getvalue())

# BIN 按 bufferView 顺序重排（每段 4 字节对齐）
chunks = bytearray()
for n, v in enumerate(J['bufferViews']):
    data = new_bytes.get(n)
    if data is None:
        data = BIN[v.get('byteOffset', 0):v.get('byteOffset', 0) + v['byteLength']]
    while len(chunks) % 4:
        chunks += b'\x00'
    v['byteOffset'] = len(chunks)
    v['byteLength'] = len(data)
    v['buffer'] = 0
    chunks += data
size = glbio.write_glb(out, J, chunks)
print('贴图 %.1f MB → %.1f MB（%d 张缩了）；文件 %.1f MB' % (before / 1e6, after / 1e6, len(new_bytes), size / 1e6))
