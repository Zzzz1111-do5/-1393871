"""读底图、显影：不带 Blender，总装那边多进程要用"""
import os, sys, numpy as np
def rexr(p):
    import OpenEXR; q = {}
    for part in OpenEXR.File(p).parts:
        for k, c in part.channels.items():
            a = np.nan_to_num(c.pixels.astype(np.float32), posinf=1e4)
            if a.ndim == 3: a = a[..., :3]
            q["C" if ("ombined" in k or k in ("RGB", "RGBA")) else k] = a
    return q
def aces(x): x = np.maximum(x, 0); return np.clip((x*(2.51*x+0.03))/(x*(2.43*x+0.59)+0.14), 0, 1)
def tone(C):
    """和跟拍那段用同一套显影"""
    p = os.environ["W"]+"/tools/film"; sys.path.insert(0, p) if p not in sys.path else None; import comp; return np.clip(comp.agx((np.maximum(C, 0)*.46*np.array([1.02, 1.0, .975])).astype(np.float32), 1.12, 1.42, 0.0), 0, 1)
def hall(C, M, y):
    """厂房里的雾气：越远越灰蓝，靠炉子那头是橙的；M：0～1 对应离镜头 1～20 米，y：主角走到哪儿"""
    import math; d = 1+19*np.clip(M, 0, 1); f = (1-np.exp(-(np.maximum(d-1.3, 0)/8.5)**1.3))[..., None].astype(np.float32); w = math.exp(-max(y+.9, 0)/2.4); col = np.array([.030, .041, .060], np.float32)*(1-.7*w)+np.array([.115, .040, .009], np.float32)*w; g = np.linspace(1.45, .55, C.shape[0], dtype=np.float32)[:, None, None]; return C*(1-.78*f)+col*f*g

def hy(t):
    """主角走到流水线哪儿（米）：和 make.py 里的时间一样"""
    global _HY
    if "_HY" not in globals():
        from scipy.interpolate import PchipInterpolator; _HY = PchipInterpolator([b*2/3 for b in (-4, 0, 3.0, 4.3, 7.9, 8.9, 11.4, 12.4, 17.4, 18.4, 21.4, 22.4, 25.3, 26.6, 28.0, 29.0, 31.0, 32.0, 60)], [-1.45, -.80, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8])
    return float(_HY(t))*.95
def film(C, k=.62):
    """显影：越亮的火越容易被三个通道各自压成柠檬黄，这里按最亮的通道整体压，色相不跑"""
    C = np.maximum(C, 0); p = aces(C); L = np.maximum(C.max(-1, keepdims=True), 1e-5); return np.clip(p*(1-k)+C*(aces(L)/L)*k, 0, 1)
