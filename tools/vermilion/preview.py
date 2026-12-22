# 《赤桥雪谷》预览用（不进游戏）：把谷地的地形切成一张带地表图的网格，和导出的几个 GLB 一起在浏览器里拼起来看。
#   python3 -I tools/vermilion/preview.py <中间文件目录> <输出目录>
import sys, os, io
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import numpy as np
from PIL import Image
from vplib import *
import terrain_np as TN
Image.MAX_IMAGE_PIXELS = None
CACHE, OUT = sys.argv[1], sys.argv[2]
os.makedirs(OUT, exist_ok=True)
G = TN.Game(dict(np.load(os.path.join(CACHE, 'grids.npz'))))
img = Image.open(os.path.join(CACHE, 'img_ground.png')).convert('RGB').resize((2048, 2048), Image.LANCZOS)
b = io.BytesIO(); img.save(b, 'JPEG', quality=88)
g = Glb(); m = g.material('ground', jpg=b.getvalue(), nearest=False, rough=1.0)
STEP = 22.4     # 8 米
for tz in range(4):
    for tx in range(4):
        n = 125
        xs = -5600 + tx * 2800 + STEP * np.arange(n + 1); zs = -5600 + tz * 2800 + STEP * np.arange(n + 1)
        XX, ZZ = np.meshgrid(xs, zs)
        H = G.terrain(XX, ZZ)
        gx = (G.terrain(XX + 6, ZZ) - G.terrain(XX - 6, ZZ)) / 12; gz = (G.terrain(XX, ZZ + 6) - G.terrain(XX, ZZ - 6)) / 12
        N = np.stack([-gx, np.ones_like(gx), -gz], -1); N /= np.linalg.norm(N, axis=-1, keepdims=True)
        V = np.stack([XX, H, ZZ], -1).reshape(-1, 3); UV = np.stack([(XX + 5600) / 11200, (ZZ + 5600) / 11200], -1).reshape(-1, 2)
        i = np.arange(n * n); r, c = i // n, i % n
        a = r * (n + 1) + c; I = np.concatenate([np.stack([a, a + n + 1, a + n + 2], 1), np.stack([a, a + n + 2, a + 1], 1)])
        g.add('T_%d_%d' % (tx, tz), V, N.reshape(-1, 3), UV, I, m)
# 水面
wm = g.material('water', color=(0.07, 0.36, 0.38), rough=0.15, metal=0.1)
V = np.array([[-1100, 0, -5700], [1100, 0, -5700], [1100, 0, 5700], [-1100, 0, 5700.0]])
g.add('Water', V, np.tile([0, 1, 0.0], (4, 1)), None, np.array([[0, 2, 1], [0, 3, 2]]), wm)
print(g.save(os.path.join(OUT, 'terrain.glb')))
