"""近景用的细节图（0.5 米一块，2048 像素，约四分之一毫米一点）：R 高低（橘皮 + 铸造坑 + 焊渣）、G 划痕和掉漆、B 落灰的花斑、A 光滑度起伏。来自 ambientCG 的扫描（CC0）+ 自己算的"""
import numpy as np, cv2, os
S = os.environ["S"]; N = 2048; r = np.random.RandomState(4)
def im(p): a = cv2.imread(p, 0).astype(np.float32)/255; return cv2.resize(a, (N, N), interpolation=cv2.INTER_AREA)
def nz(b, seed):
    """b：谱的斜率；可循环"""
    f = np.hypot(*np.meshgrid(np.fft.fftfreq(N), np.fft.fftfreq(N))); f[0, 0] = 1; z = np.fft.ifft2(np.fft.fft2(np.random.RandomState(seed).randn(N, N))/f**b).real; z -= z.mean(); return (z/z.std()).astype(np.float32)
def band(lo, hi, seed): f = np.hypot(*np.meshgrid(np.fft.fftfreq(N), np.fft.fftfreq(N))); z = np.fft.ifft2(np.fft.fft2(np.random.RandomState(seed).randn(N, N))*np.exp(-(np.log(np.maximum(f, 1e-6)/np.sqrt(lo*hi))/np.log(hi/lo)*2)**2)).real; return (z/z.std()).astype(np.float32)
ss = lambda x, a, b: np.clip((x-a)/(b-a), 0, 1)**2*(3-2*np.clip((x-a)/(b-a), 0, 1))
T = S+"/tex"; peel = band(0.02, 0.06, 1)*0.5+band(0.08, 0.2, 2)*0.35; cast = band(0.006, 0.02, 3); pits = -ss(band(0.03, 0.09, 5), 2.0, 3.2)*3.0; h = peel*0.35+cast*0.55+pits
scr = im(f"{T}/Scratches003/Scratches003_2K-JPG_Opacity.jpg"); s1 = im(f"{T}/SurfaceImperfections003/SurfaceImperfections003_2K-JPG_Opacity.jpg"); s2 = im(f"{T}/SurfaceImperfections013/SurfaceImperfections013_2K-JPG_Opacity.jpg"); print([round(float(x.mean()), 3) for x in (scr, s1, s2)])
own = np.zeros((N, N), np.float32)
for i in range(420):      # 细划痕：短、方向乱、深浅不一
    x, y = r.rand(2)*N; a = r.normal(0.3, 0.7); L = r.gamma(2, 45); w = r.choice([1, 1, 1, 2]); v = r.rand()**2; p = [(int(x+math_), int(y+m2)) for math_, m2 in ((0, 0), (L*np.cos(a), L*np.sin(a)))]
    for dx in (-N, 0, N):
        for dy in (-N, 0, N): cv2.line(own, (p[0][0]+dx, p[0][1]+dy), (p[1][0]+dx, p[1][1]+dy), float(v), int(w), cv2.LINE_AA)
chips = ss(band(0.012, 0.05, 9)+0.7*nz(1.6, 10), 2.35, 2.6); wear = np.clip(np.maximum(np.maximum(own*0.9, scr/max(scr.max(), .01)*0.8), chips), 0, 1); h = h-wear*1.6
g = ss(nz(1.35, 12)*0.75+band(0.05, 0.2, 13)*0.35, -1.2, 1.6); sm = np.clip(0.5+(s1-s1.mean())*1.2+(s2-s2.mean())*1.0+nz(1.2, 14)*0.10, 0, 1); h = np.clip(0.5+h*0.085, 0, 1)
out = np.stack([h, wear, g, sm], -1); os.makedirs(T+"/detail", exist_ok=True); cv2.imwrite(T+"/detail/rgb.png", (out[..., [2, 1, 0]]*255+.5).astype(np.uint8)); cv2.imwrite(T+"/detail/h.png", (out[..., 0]*65535).astype(np.uint16)); cv2.imwrite(T+"/detail/s.png", (sm*255).astype(np.uint8)); print("好了", out.reshape(-1, 4).mean(0), out.reshape(-1, 4).std(0))
