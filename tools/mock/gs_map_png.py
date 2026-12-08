#!/usr/bin/env python3
# 大战略：把 tools/mock/gs_map.lua 写出来的格子画成图（政治图：国家颜色 + 地形明暗 + 省 / 地区 / 国界 + 大城市）
#   python3 -I tools/mock/gs_map_png.py map.json out.png
import json, sys
from PIL import Image, ImageDraw

COL = [(168, 74, 60), (70, 104, 150), (196, 164, 82), (92, 130, 88), (128, 84, 120), (184, 120, 70), (210, 200, 168), (58, 92, 96),
       (150, 150, 160), (64, 128, 138), (176, 146, 60), (120, 140, 176), (140, 110, 84), (196, 104, 104), (96, 96, 72), (170, 186, 200)]
TER = {"plains": 1.0, "forest": 0.82, "hills": 0.9, "mountain": 0.72, "marsh": 0.86, "desert": 1.08, "urban": 1.0}


def main(src, out):
    d = json.load(open(src))
    W, H = d["W"], d["H"]
    S = 5
    img = Image.new("RGB", (W * S, H * S), (40, 62, 78))
    px = img.load()
    cells = d["cells"]
    for j in range(H):
        for i in range(W):
            p, st, nat, h, cls = cells[j][i]
            if p == 0:
                c = (40, 62, 78)
            else:
                base = COL[(nat - 1) % len(COL)]
                k = TER.get(cls, 1.0) * (0.92 + min(0.2, (h - 22) / 60))
                c = tuple(max(0, min(255, int(v * k))) for v in base)
            for y in range(S):
                for x in range(S):
                    px[i * S + x, j * S + y] = c
    dr = ImageDraw.Draw(img)
    # 边界：省（细、淡）、地区（中）、国家（粗、黑）
    for j in range(H):
        for i in range(W):
            p, st, nat, _, _ = cells[j][i]
            if p == 0:
                continue
            for di, dj in ((1, 0), (0, 1)):
                ni, nj = i + di, j + dj
                if ni >= W or nj >= H:
                    continue
                q, st2, nat2, _, _ = cells[nj][ni]
                if q == 0 or q == p:
                    continue
                if nat2 != nat:
                    col, wd = (20, 20, 20), 2
                elif st2 != st:
                    col, wd = (60, 60, 60), 1
                else:
                    col, wd = (110, 110, 110), 1
                if di == 1:
                    x = (i + 1) * S
                    dr.line([(x, j * S), (x, (j + 1) * S)], fill=col, width=wd)
                else:
                    y = (j + 1) * S
                    dr.line([(i * S, y), ((i + 1) * S, y)], fill=col, width=wd)
    for ci, cj, vp in d["cities"]:
        r = 3 if vp < 20 else 5
        cx, cy = ci * S + S // 2, cj * S + S // 2
        dr.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(250, 246, 230), outline=(20, 20, 20))
    img.save(out)
    print("写到", out)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
