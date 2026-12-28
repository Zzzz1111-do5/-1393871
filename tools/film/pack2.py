"""第二部片子用的扫描图打包：R、G = 法线 xy，B = 明暗（1/3 处是平均亮度）。FILM=… python pack2.py"""
import numpy as np, cv2, os
F = os.environ["FILM"]
def pack(n, out, sm=60, lim=(0.35, 2.2)):
    d = f"{F}/assets/ph/tex/{n}/{n}_"; c = cv2.imread(d+"Diffuse_4k.jpg")[..., ::-1].astype(np.float32)/255; c = np.where(c <= 0.04045, c/12.92, ((c+0.055)/1.055)**2.4); l = c@np.array([0.2126, 0.7152, 0.0722], np.float32); b = cv2.blur(cv2.copyMakeBorder(l, 512, 512, 512, 512, cv2.BORDER_WRAP), (511, 511))[512:-512, 512:-512]; l = l/(0.7*b+0.3*l.mean()); nr = cv2.imread(d+"nor_gl_4k.jpg"); ao = cv2.imread(d+"AO_4k.jpg"); a = (ao[..., 0].astype(np.float32)/255 if ao is not None else 1.0); l = np.clip(l*(0.35+0.65*a)/np.mean(0.35+0.65*a), *lim); print(out, np.percentile(l, [1, 50, 99]).round(2)); cv2.imwrite(f"{F}/assets/tread/{out}.png", np.stack([np.clip(l/3, 0, 1)*255+0.5, nr[..., 1], nr[..., 2]], -1).astype(np.uint8), [cv2.IMWRITE_PNG_COMPRESSION, 3])
pack("dry_ground_rocks", "dryrock"); pack("mud_cracked_dry_riverbed_002", "mud"); pack("sandstone_cracks", "sandst")
