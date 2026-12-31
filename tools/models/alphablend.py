#!/usr/bin/env python3
# 叶片镂空材质 glTF MASK → BLEND（用户 11-29 截图：雪地上一团团黑的「晶体」——冬季树包的叶片卡片整片画成了实心）
#   Studio「导入 3D」把 BLEND 材质导成 SurfaceAppearance.AlphaMode = Transparency（同一批导入的体积云 clouds.glb 是 BLEND，游戏里是镂空的），
#   MASK 没导成 Transparency，透明的地方照样画出来。只改 GLB 的 JSON 块（材质的 alphaMode、去掉 alphaCutoff），网格、贴图原样留着。
#   用法：python3 -I tools/models/alphablend.py models/scenery/winter.glb [更多 .glb]（在仓库根目录跑）
import json, os, struct, sys


def read_glb(fn):
  data = open(fn, 'rb').read()
  magic, ver, total = struct.unpack_from('<III', data, 0)
  assert magic == 0x46546C67, fn
  off, chunks = 12, []
  while off < total:
    clen, ctype = struct.unpack_from('<II', data, off)
    chunks.append([ctype, data[off + 8:off + 8 + clen]])
    off += 8 + clen
  return ver, chunks


def write_glb(fn, ver, chunks):
  body = b''
  for ctype, payload in chunks:
    pad = (-len(payload)) % 4
    payload = payload + ((b' ' if ctype == 0x4E4F534A else b'\x00') * pad)
    body += struct.pack('<II', len(payload), ctype) + payload
  open(fn, 'wb').write(struct.pack('<III', 0x46546C67, ver, 12 + len(body)) + body)


def main():
  for fn in sys.argv[1:]:
    ver, chunks = read_glb(fn)
    js = json.loads(chunks[0][1])
    n = 0
    for m in js.get('materials', []):
      if m.get('alphaMode') == 'MASK':
        m['alphaMode'] = 'BLEND'
        m.pop('alphaCutoff', None)
        n += 1
    if n:
      chunks[0][1] = json.dumps(js, separators=(',', ':'), ensure_ascii=False).encode('utf-8')
      write_glb(fn, ver, chunks)
    print(os.path.basename(fn), 'MASK → BLEND：', n, '个材质')


if __name__ == '__main__':
  main()
