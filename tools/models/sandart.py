"""沙地的风纹（四边接得上）→ ReplicatedStorage/SandArt.lua 里的一张高度图；法线、颜色细节由客户端 Client/BakeArt.lua 现算（少存两张图）。
  python tools/models/sandart.py [预览图.jpg]
  一张 1024 点见方铺 51.2 格（18 米）；风纹间距 0.9 格上下（三十来厘米），一道道弯着走、会分叉接上（几十列方向差不多的波叠出来的：波对消的地方自然就分叉），背风面陡、迎风面缓"""
import sys, os, numpy as np, cv2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import imgcodec as ic
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); N = 1024; R = np.random.RandomState(20261228)
u = np.arange(N)/N; X, Y = np.meshgrid(u, u)
def field(k0, sa, sc, n):
    """方向 k0（每边几个波）附近的一把波：沿方向散 sa、横着散 sc → 复数场"""
    k0 = np.array(k0, float); L = np.hypot(*k0); a = k0/L; b = np.array([-a[1], a[0]]); seen = set(); F = np.zeros((N, N), complex)
    while len(seen) < n:
        q = np.round(k0+a*R.randn()*sa+b*R.randn()*sc).astype(int)
        if tuple(q) in seen: continue
        seen.add(tuple(q)); F += np.exp(-.5*(((q-k0)@a/sa)**2*.2+((q-k0)@b/sc)**2*.2))*np.exp(2j*np.pi*(q[0]*X+q[1]*Y+R.rand()))
    return F/np.sqrt((np.abs(F)**2).mean())
def saw(p, k): return np.sin(p+k*np.sin(p)*.5+.35*np.sin(p+.9))      # 一边陡一边缓
def blur(a, s): return np.real(np.fft.ifft2(np.fft.fft2(a)*np.exp(-2*(np.pi*s)**2*(np.fft.fftfreq(N)[:, None]**2+np.fft.fftfreq(N)[None]**2))))
A = field((55, -13), 2.6, 7.5, 60); B = field((96, -34), 5, 15, 60); M = blur(R.randn(N, N), 55); M = M/M.std(); D = field((7, -2), 1.4, 2.6, 16); W = blur(R.randn(N, N), 1.1); W /= W.std()
amp = np.clip(np.abs(A), .12, 1.5)**.8*np.clip(.72+.34*M, .22, 1.25); h = saw(np.angle(A), .55)*amp+.16*saw(np.angle(B), .4)*np.clip(np.abs(B), .2, 1.4)*np.clip(1.1-.5*M, .4, 1.8)+.55*np.real(D)+.09*W
h = blur(h, .9); h = (h-h.mean())/h.std(); im = np.clip(128+h*34, 0, 255); b = ic.raw([im], [ic.table(87, flat=True)]); r = ic.dec(b)[0]
print("压后", len(ic.pack(b))//1024, "KB 误差", round(float(np.sqrt(((r-im)**2).mean())), 2), "接缝", round(float(np.abs(im[:, 0]-im[:, -1]).mean()/np.abs(im[:, 0]-im[:, 1]).mean()), 2))
ic.lua(ROOT+"/src/ReplicatedStorage/SandArt.lua", "-- 沙地的风纹（高度图，四边接得上）：tools/models/sandart.py 生成，别手改；格式见 ImgCodec.lua", {"ripple": b})
if len(sys.argv) > 1:      # 预览：两块接两块，低太阳照着
    s = float(sys.argv[2]) if len(sys.argv) > 2 else .0135; gx = (np.roll(r, -1, 1)-np.roll(r, 1, 1))*s; gy = (np.roll(r, -1, 0)-np.roll(r, 1, 0))*s; n = np.stack([-gx, -gy, np.ones_like(gx)], -1); n /= np.linalg.norm(n, axis=-1, keepdims=True); e, a = np.radians(17.4), np.radians(27.9); L = np.array([np.cos(e)*np.cos(a), -np.cos(e)*np.sin(a), np.sin(e)])
    sh = np.maximum(n@L, 0)[..., None]*3.0*np.array([1, .76, .51])+np.array([.44, .53, .63]); alb = np.array([.435, .281, .203])*(1+.10*(r-128)[..., None]/60); c = np.clip(alb*sh*.69, 0, 1); c = np.where(c < .0031308, c*12.92, 1.055*c**(1/2.4)-.055); c = (np.tile(c, (2, 2, 1))*255).astype(np.uint8)[..., ::-1]; cv2.imwrite(sys.argv[1], np.hstack([cv2.resize(c, (900, 900), interpolation=cv2.INTER_AREA), cv2.resize(c[:512, :512], (900, 900), interpolation=cv2.INTER_CUBIC)]), [1, 90])
