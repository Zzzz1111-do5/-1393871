"""贴花取色：u 向右、v 向上，0～1 之外是 0"""
import numpy as np, cv2
def clip(im, u, v):
    h, w = im.shape[:2]; n = len(u); k = -n % 64; x, y = (np.pad(np.asarray(a, np.float32), (0, k), mode="edge").reshape(-1, 64) for a in (u*w-.5, (1-v)*h-.5)); r = np.concatenate([cv2.remap(im, x[i:i+16384], y[i:i+16384], cv2.INTER_AREA, borderMode=cv2.BORDER_CONSTANT, borderValue=0) for i in range(0, len(x), 16384)]).reshape(-1)[:n]; return r
