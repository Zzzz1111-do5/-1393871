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
