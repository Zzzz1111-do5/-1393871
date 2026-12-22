# Roblox 地形体素（Terrain.SmoothGrid）的编码 / 解码——格式是对着 codex 的《雾冠河谷》工程量出来的（12-21）：
#   它的 Land 模块里有 832 × 704 的高度表和「照表写体素」的算法（Land.Build），地点文件里又有写好的 SmoothGrid；
#   照下面的格式解出来的 3437 万个体素，材质和照表算的一个不差，再编回去和原文件一个字节不差。
#   · 开头两个字节 01 05（版本 1、一块 2^5 = 32 个体素见方；一个体素 4 格）
#   · 一块一块存，全是空气的块不存。顺序：Z 最外、X、Y 最里。每块先是 12 个字节的块坐标——和上一块的差（第一块是和 0 的差），
#     三个 32 位有符号整数（大端），按字节交错：x 的最高字节、y 的、z 的、x 的次高字节……
#   · 然后是这一块的 32768 个体素，顺序 Y 最外、Z、X 最里，按「一样的连着算一段」存：
#     一个标志字节：低 6 位是材质号（0 空气、1 水、2 草……同 Enum.Material 在地形里的内部编号，见 MATERIALS），
#     0x40 = 后面跟一个字节的占有率（体素被填了多少：(字节 + 1) / 256；不带就是满的，空气是 0），
#     0x80 = 后面再跟一个字节的段长（字节 + 1 个，最多 256）。解的时候两个标志都认；编的时候没填满的体素不合段（同 codex 的文件）
#   只是数据的读写，不依赖 Roblox。引擎认不认照这个格式新写的数据没法在这台机器上验证——游戏开服时会打几条射线核对地形
#   （Map.BAKE_CHECK），对不上就照老办法现写。
import numpy as np

MATERIALS = ["Air", "Water", "Grass", "Slate", "Concrete", "Brick", "Sand", "WoodPlanks", "Rock", "Glacier", "Snow", "Sandstone",
             "Mud", "Basalt", "Ground", "CrackedLava", "Asphalt", "Cobblestone", "Ice", "LeafyGrass", "Salt", "Limestone", "Pavement"]

def _coord(b):
    v = []
    for k in range(3):
        x = (b[k] << 24) | (b[3 + k] << 16) | (b[6 + k] << 8) | b[9 + k]
        v.append(x - (1 << 32) if x >= 1 << 31 else x)
    return v

def decode(raw):
    """→ [( (cx, cy, cz), mats[32768] uint8, occ[32768] uint8 )]，体素下标 = y * 1024 + z * 32 + x；occ 是原字节（满 = 255，空气 = 0）"""
    assert raw[0] == 1 and raw[1] == 5, '不认识的 SmoothGrid 开头'
    p, n, cur, out = 2, len(raw), [0, 0, 0], []
    while p < n:
        d = _coord(raw[p:p + 12]); p += 12
        cur = [cur[0] + d[0], cur[1] + d[1], cur[2] + d[2]]
        mats = np.zeros(32768, dtype=np.uint8); occ = np.zeros(32768, dtype=np.uint8)
        i = 0
        while i < 32768:
            f = raw[p]; p += 1
            o = 255
            if f & 0x40: o = raw[p]; p += 1
            c = 1
            if f & 0x80: c = raw[p] + 1; p += 1
            m = f & 0x3F
            if m == 0 and not (f & 0x40): o = 0
            mats[i:i + c] = m; occ[i:i + c] = o
            i += c
        assert i == 32768, '一块的体素数不对'
        out.append((tuple(cur), mats, occ))
    return out

def _runs(mats, occ):
    """一块的 32768 个体素 → 字节。一样的（材质、占有率）连着算一段，一段最多 256 个"""
    key = mats.astype(np.int32) * 256 + occ
    brk = np.flatnonzero(np.diff(key)) + 1
    starts = np.concatenate(([0], brk)); ends = np.concatenate((brk, [len(key)]))
    out = bytearray()
    for s, e in zip(starts.tolist(), ends.tolist()):
        m = int(mats[s]); o = int(occ[s])
        full = (o == 255) if m != 0 else (o == 0)
        n = e - s
        if not full:
            # 没填满的体素一个一个存，不合成一段（codex 的文件里从来没有「带占有率又带段长」的标志；照它的来，保险）
            out += bytes((m | 0x40, o)) * n
            continue
        while n > 0:
            c = min(n, 256)
            if c > 1:
                out.append(m | 0x80); out.append(c - 1)
            else:
                out.append(m)
            n -= c
    return bytes(out)

def encode(chunks):
    """chunks: {(cx, cy, cz): (mats, occ)}；全是空气的块跳过。顺序 Z、X、Y"""
    out = bytearray(b'\x01\x05')
    cur = (0, 0, 0)
    for key in sorted(chunks.keys(), key=lambda c: (c[2], c[0], c[1])):
        mats, occ = chunks[key]
        if not mats.any(): continue
        d = [(key[k] - cur[k]) & 0xFFFFFFFF for k in range(3)]
        for sh in (24, 16, 8, 0):
            for k in range(3): out.append((d[k] >> sh) & 0xFF)
        cur = key
        out += _runs(mats, occ)
    return bytes(out)

def from_height(hv, mat, y_shift=0, water_top=5, deep=3, floor_layers=0, rock=8, water=1):
    """照 codex 的 Land.Build 写体素。hv[z][x]：这一列的高（体素数 × 32）；mat[z][x]：顶上的材质号；
    y_shift：整体往下挪几个体素；water_top：原来第几层以下没地的地方是水（挪了以后跟着挪）；deep：离地表这么多体素以下换成岩石；
    floor_layers：最底下再垫几层实心岩石（挪下去以后海底不悬空）。返回 {块坐标: (mats, occ)}"""
    H, W = hv.shape
    assert W % 32 == 0 and H % 32 == 0
    h = hv.astype(np.float64) / 32.0 - y_shift            # 挪了以后的高（体素）
    top = int(np.ceil(h.max()))
    lo = -y_shift - floor_layers                          # 最底下一层的层号
    cy0, cy1 = lo // 32, (top - 1) // 32
    chunks = {}
    cx0, cz0 = -(W // 64), -(H // 64)                     # 表的正中在原点
    for cy in range(cy0, cy1 + 1):
        layers = np.arange(cy * 32, cy * 32 + 32)         # 这一层盖 [4L, 4L + 4)
        for bz in range(H // 32):
            hz = h[bz * 32:bz * 32 + 32]; tz = mat[bz * 32:bz * 32 + 32]
            for bx in range(W // 32):
                hh = hz[:, bx * 32:bx * 32 + 32]          # [z][x]
                tt = tz[:, bx * 32:bx * 32 + 32]
                delta = hh[None, :, :] - layers[:, None, None]            # [y][z][x]：这一层底到地表还有多少
                solid = delta > 0
                m = np.where(delta >= deep, rock, tt[None, :, :]).astype(np.uint8)
                o = np.clip(np.floor(np.minimum(delta, 1.0) * 256 + 1e-9) - 1, 0, 255).astype(np.uint8)
                wet = (~solid) & (layers[:, None, None] < water_top - y_shift) & (layers[:, None, None] >= -y_shift)
                below = layers[:, None, None] < -y_shift                   # 原来第 0 层以下：垫的岩石
                mm = np.where(solid, m, np.where(wet, water, 0)).astype(np.uint8)
                oo = np.where(solid, o, np.where(wet, 255, 0)).astype(np.uint8)
                if floor_layers:
                    fill = below & (layers[:, None, None] >= lo)
                    mm = np.where(fill, rock, mm).astype(np.uint8); oo = np.where(fill, 255, oo).astype(np.uint8)
                if mm.any():
                    chunks[(cx0 + bx, cy, cz0 + bz)] = (mm.reshape(-1), oo.reshape(-1))
    return chunks
