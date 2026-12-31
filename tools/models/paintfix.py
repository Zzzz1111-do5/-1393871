#!/usr/bin/env python3
# 没贴图的原模型：材质底色是转换时留下的占位色（猎豹防空坦克整车粉红、BMP-2 淡紫粉——游戏里就是这个颜色，Tint.lua 按它上色）。
#   按 tools/models/paintfix.json 把这些材质的 baseColorFactor 改成真车的涂装色（sRGB 0–255，写进去换成线性），只动 GLB 的 JSON 块，
#   网格、贴图那块二进制原样留着。改完跑 python3 -I tools/models/tint.py 重新生成 ImportedTint.lua（游戏里没贴图的零件按它上色）
#   用法：python3 -I tools/models/paintfix.py（在仓库根目录跑）
import json, os, struct, sys

ROOT = os.getcwd()
CFG = os.path.join(ROOT, 'tools', 'models', 'paintfix.json')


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


def lin(c):
  c = c / 255.0
  return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def main():
  cfg = json.load(open(CFG, encoding='utf-8'))
  for key, mats in cfg.items():
    if key.startswith('_'):
      continue
    fn = os.path.join(ROOT, 'models', 'veh', key + '.glb')
    ver, chunks = read_glb(fn)
    js = json.loads(chunks[0][1])
    hit = 0
    for m in js.get('materials', []):
      rgb = mats.get(m.get('name'))
      if rgb is None:
        continue
      pbr = m.setdefault('pbrMetallicRoughness', {})
      a = (pbr.get('baseColorFactor') or [1, 1, 1, 1])[3]
      pbr['baseColorFactor'] = [round(lin(v), 6) for v in rgb] + [a]
      hit += 1
    miss = [n for n in mats if n not in {m.get('name') for m in js.get('materials', [])}]
    chunks[0][1] = json.dumps(js, separators=(',', ':'), ensure_ascii=False).encode('utf-8')
    write_glb(fn, ver, chunks)
    print(key, '改了', hit, '个材质', ('；没找到：' + '、'.join(miss)) if miss else '')
    if miss:
      sys.exit(1)


if __name__ == '__main__':
  main()
