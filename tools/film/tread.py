"""履带压在沙子上的印子：双胶块履带板、块间的沙埂、两侧翻起来的沙埂和土块。输出坡度 + 深浅的贴图，沿路 64 块履带板才重复一次"""
import numpy as np, cv2, os
from scipy.ndimage import gaussian_filter
F = os.environ["FILM"]; PITCH = 0.156; NL = 64; NU = 6144; NW = 512; HW = 0.75
def ss(x, a, b): t = np.clip((x-a)/(b-a), 0, 1); return t*t*(3-2*t)
R = np.random.RandomState(4); du = PITCH*NL/NU; dw = 2*HW/NW
def noise(sig_m, seed):      # 沿 u 首尾相接
    q = np.random.RandomState(seed).randn(NU, NW); n = gaussian_filter(q, (sig_m/du, sig_m/dw), mode=("wrap", "nearest")); return n/n.std()
u = (np.arange(NU)+0.5)*du; w = -HW+(np.arange(NW)+0.5)*dw; U, W = np.meshgrid(u, w, indexing="ij")
n1 = noise(0.10, 1); n2 = noise(0.030, 2); n3 = noise(0.011, 3); n4 = noise(0.0045, 5); wob = 0.006*noise(0.05, 7)
link = np.floor(U/PITCH).astype(int) % NL; f = (U/PITCH) % 1.0; amp = (0.72+0.28*R.rand(NL))[link]; fill = np.clip(0.5+0.35*n1, 0, 1)
e = np.abs(W)+wob+0.004*n2; band = ss(e, 0.305, 0.268)
def rrect(x, y, hx, hy, r, s): qx = np.abs(x)-hx+r; qy = np.abs(y)-hy+r; d = np.hypot(np.maximum(qx, 0), np.maximum(qy, 0))+np.minimum(np.maximum(qx, qy), 0)-r; return ss(d, s, -s)
x = (f-0.5)*PITCH+0.004*n2*0.6; pad = np.zeros_like(U)
for c in (-0.139, 0.139): pad = np.maximum(pad, rrect(W-c+0.003*n2, x, 0.114, 0.050, 0.016, 0.0075))
pad = pad*amp*(1-0.55*ss(fill, 0.62, 0.95))
rim = np.exp(-((e-0.352-0.012*n1)/0.046)**2)*(0.75+0.45*np.clip(n2, -1, 1.6)); clod = ss(n3+0.6*n2, 1.15, 1.9)*np.exp(-((e-0.37)/0.085)**2)
h = -0.017*band-0.020*pad*band+0.021*rim*(1-band)+0.012*clod+0.0016*n3*(0.35*band+0.9*np.exp(-((e-0.36)/0.10)**2))+0.0007*n4*np.exp(-(e/0.42)**4)
edge = ss(np.abs(W), HW-0.01, HW-0.12); h = h*edge; h = gaussian_filter(h, (0.0022/du, 0.0022/dw), mode=("wrap", "nearest"))
gu = (np.roll(h, -1, 0)-np.roll(h, 1, 0))/(2*du); gw = np.gradient(h, dw, axis=1); gu[:, :2] = gu[:, -2:] = gw[:, :2] = gw[:, -2:] = 0
print("slope", np.percentile(np.abs(gu), [50, 95, 99.5]).round(2), np.percentile(np.abs(gw), [50, 95, 99.5]).round(2), "h", h.min().round(4), h.max().round(4))
tone = 0.5-0.5*band*(0.42+0.58*pad)+0.5*np.clip(rim*(1-band)+0.8*clod, 0, 1)*0.8; tone[:, :2] = tone[:, -2:] = 0.5
S = 1.5; im = np.stack([np.clip(tone, 0, 1), np.clip(gw/S*0.5+0.5, 0, 1), np.clip(gu/S*0.5+0.5, 0, 1)], -1)       # BGR 存盘 → R=gu G=gw B=深浅
im = np.transpose(im, (1, 0, 2))[::-1]       # 图的横轴=沿路，纵轴=横向（v 朝上）
cv2.imwrite(f"{F}/assets/tread/tread.png", (im*65535+0.5).astype(np.uint16)); L = np.array([-0.55, 0.45, 0.70]); L = L/np.linalg.norm(L); nl = np.maximum(0, (-gu*L[0]-gw*L[1]+L[2])/np.sqrt(1+gu**2+gw**2)); cv2.imwrite(f"{F}/assets/tread/look.jpg", (np.clip(nl.T[::-1][:, :1400], 0, 1)*235).astype(np.uint8))
# ---- 沙地扫描图打包：法线 xy + 明暗系数放进一张图，渲染时少采样三次 ----
def pack(n, lum, out):
    d = f"{F}/assets/ph/tex/{n}/{n}_"; c = cv2.imread(d+"Diffuse_4k.jpg")[..., ::-1].astype(np.float32)/255; c = np.where(c <= 0.04045, c/12.92, ((c+0.055)/1.055)**2.4); l = c@np.array([0.2126, 0.7152, 0.0722], np.float32); nr = cv2.imread(d+"nor_gl_4k.jpg")
    cv2.imwrite(f"{F}/assets/tread/{out}.png", np.stack([np.clip(lum(l, d), 0, 1)*255+0.5, nr[..., 1], nr[..., 2]], -1).astype(np.uint8), [cv2.IMWRITE_PNG_COMPRESSION, 3])
def kA(l, d): h = cv2.imread(d+"Displacement_4k.png", cv2.IMREAD_UNCHANGED).astype(np.float32); h = (h if h.ndim == 2 else h[..., 0]); h = h/(65535.0 if h.max() > 255 else 255.0); t = np.clip((h-0.25)/0.5, 0, 1); k = (l/0.32*0.55+0.45)*(0.93+0.13*t*t*(3-2*t)); print("kA", np.percentile(k, [0.1, 50, 99.9])); return (k-0.65)/0.5
def kG(l, d): print("kG", np.percentile(l/0.17, [0.1, 50, 99.9])); return l/0.17/3.0
pack("aerial_beach_01", kA, "beach"); pack("gravelly_sand", kG, "gravel")
