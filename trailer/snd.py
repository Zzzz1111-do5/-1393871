"""声音工具：48k 双声道 float32，形状 (2, n)"""
import numpy as np, os, glob, math, functools
from scipy.signal import butter, sosfilt, sosfiltfilt, fftconvolve, resample_poly
SR = 48000; S = os.environ["S"]; NT = S+"/aud/notes"
db = lambda x: 10**(x/20)
def st(x): x = np.asarray(x, np.float32); return x if x.ndim == 2 else np.stack([x, x])
def T(d): return np.arange(int(round(d*SR)))/SR
def flt(x, hp=None, lp=None, o=2):
    if hp: x = sosfilt(butter(o, hp, "hp", fs=SR, output="sos"), x, axis=-1)
    if lp and lp < SR/2-100: x = sosfilt(butter(o, lp, "lp", fs=SR, output="sos"), x, axis=-1)
    return np.asarray(x, np.float32)
def peq(x, f, g, q=0.9):
    A = 10**(g/40); w = 2*math.pi*f/SR; a = math.sin(w)/(2*q); c = math.cos(w); b = np.array([1+a*A, -2*c, 1-a*A]); d = np.array([1+a/A, -2*c, 1-a/A]); return sosfilt(np.array([[*(b/d[0]), *(d/d[0])]]), x, axis=-1).astype(np.float32)
def shelf(x, f, g, hi=True):
    A = 10**(g/40); w = 2*math.pi*f/SR; c = math.cos(w); s = math.sin(w); al = s/2*math.sqrt(2); k = 2*math.sqrt(A)*al; e = 1 if hi else -1; b = A*np.array([(A+1)+e*(A-1)*c+k, -2*e*((A-1)+e*(A+1)*c), (A+1)+e*(A-1)*c-k]); d = np.array([(A+1)-e*(A-1)*c+k, 2*e*((A-1)-e*(A+1)*c), (A+1)-e*(A-1)*c-k]); return sosfilt(np.array([[*(b/d[0]), *(d/d[0])]]), x, axis=-1).astype(np.float32)
def fade(x, a=0.003, b=0.02): x = np.array(x, np.float32); n = x.shape[-1]; i = min(n, max(1, int(a*SR))); j = min(n, max(1, int(b*SR))); x[..., :i] *= np.sin(np.linspace(0, math.pi/2, i))**2; x[..., n-j:] *= np.cos(np.linspace(0, math.pi/2, j))**2; return x
def env(x, pts): p = np.array(pts, float); return x*np.interp(np.arange(x.shape[-1])/SR, p[:, 0], p[:, 1]).astype(np.float32)
def sat(x, g=2.0): return (np.tanh(x*g)/np.tanh(g)).astype(np.float32)
def noise(d, seed=0, ch=2): return np.random.RandomState(seed).randn(ch, int(round(d*SR))).astype(np.float32)*0.25
def pk(x, d=0.0): return x*db(d)/(np.percentile(np.abs(x), 99.95)+1e-9)
def rs(x, r):
    """变速变调：r > 1 变高变快"""
    if abs(r-1) < 1e-4: return x
    n = int(x.shape[-1]/r); i = np.arange(n)*r; j = np.minimum(i.astype(int), x.shape[-1]-2); f = (i-j).astype(np.float32); return x[..., j]*(1-f)+x[..., j+1]*f
def pan(x, p=0.0, w=1.0):
    """p -1～1；w 宽度"""
    x = st(x); m = (x[0]+x[1])/2; s = (x[0]-x[1])/2*w; a = (p+1)*math.pi/4; return np.stack([(m+s)*math.cos(a), (m-s)*math.sin(a)])*math.sqrt(2)
@functools.lru_cache(None)
def ir(kind):
    r = np.random.RandomState(7); d, pre, bands = dict(hall=(3.4, .022, ((60, 250, 2.9, .9), (250, 1200, 2.6, 1.0), (1200, 4500, 1.9, .55), (4500, 14000, 0.9, .22))), huge=(6.5, .035, ((35, 200, 6.0, 1.2), (200, 1000, 4.6, 1.0), (1000, 4000, 2.8, .40), (4000, 12000, 1.1, .12))), steel=(2.2, .004, ((90, 400, 1.6, .7), (400, 1800, 1.7, 1.0), (1800, 6000, 1.1, .8), (6000, 15000, 0.5, .35))), tank=(0.55, .002, ((120, 500, .35, 1.0), (500, 2200, .28, .9), (2200, 8000, .16, .5))), desert=(3.8, .06, ((50, 300, 2.6, 1.0), (300, 1500, 1.9, .55), (1500, 5000, .9, .16))))[kind]; n = int(d*SR); t = np.arange(n)/SR; o = np.zeros((2, n), np.float32)
    for lo, hi, t60, a in bands: b = flt(r.randn(2, n).astype(np.float32), lo, hi); o += b/b.std()*a*np.exp(-6.9*t/t60).astype(np.float32)
    o *= np.minimum(1, t/0.012 if kind in ("hall", "huge", "desert") else 1).astype(np.float32)
    for i in range(14 if kind != "desert" else 5): k = int((pre+r.rand()*0.09)*SR); o[r.randint(2), k % n] += r.choice((-1, 1))*o.std()*r.uniform(3, 9)*(1-i/20)
    if kind == "steel": o += sum(np.sin(2*math.pi*f*t+r.rand()*6)*np.exp(-t*5.0)*0.22 for f in (187, 311, 523, 846, 1290))
    p = int(pre*SR); o = np.concatenate([np.zeros((2, p), np.float32), o], 1); return (o/np.sqrt((o**2).sum(1)).mean()).astype(np.float32)
def rev(x, kind="hall", g=-12.0, lp=None, hp=None):
    x = st(x); w = np.stack([fftconvolve(x[c], ir(kind)[c]) for c in (0, 1)]).astype(np.float32)
    return flt(w, hp, lp)*db(g) if (lp or hp) else w*db(g)
def add(a, b):
    a, b = st(a), st(b); n = max(a.shape[1], b.shape[1]); o = np.zeros((2, n), np.float32); o[:, :a.shape[1]] += a; o[:, :b.shape[1]] += b; return o
def wet(x, kind="hall", g=-12.0, **k): return add(x, rev(x, kind, g, **k))
class Bus:
    def __init__(s, d): s.x = np.zeros((2, int(d*SR)), np.float32)
    def put(s, x, t, g=0.0, p=0.0, w=1.0):
        x = pan(x, p, w)*db(g); i = int(round(t*SR)); a = max(0, -i); i = max(0, i); n = min(x.shape[1]-a, s.x.shape[1]-i)
        if n > 0: s.x[:, i:i+n] += x[:, a:a+n].astype(np.float32)
@functools.lru_cache(None)
def raw(k, m):
    x = np.load(f"{NT}/{k}_{m}.npy").T.astype(np.float32); e = np.sqrt(np.convolve((x**2).mean(0), np.ones(384)/384, "same")); i = int(np.argmax(e > 0.35*e.max())); return x[:, max(0, i-int(0.020*SR)):]/(np.percentile(np.abs(x), 99.8)+1e-9)
@functools.lru_cache(None)
def have(k): return sorted(int(f.split("_")[-1][:-4]) for f in map(os.path.basename, glob.glob(f"{NT}/{k}_*.npy")) if f[len(k)+1:-4].isdigit())
def note(k, m, d, cents=0.0, seed=0, alt=0):
    """一个音：找最近的录音，差几个半音就变速；够不着时长就循环尾巴"""
    H = have(k); q = sorted(H, key=lambda h: abs(h-m)+0.01*(h < m)); h = q[min(alt, len(q)-1)] if alt and abs(q[min(alt, len(q)-1)]-m) <= 3 else q[0]; x = rs(raw(k, h), 2**((m-h)/12+cents/1200)); n = int(d*SR)
    if x.shape[1] < n:
        a = int(x.shape[1]*0.35); b = int(x.shape[1]*0.82); L = b-a; xf = min(int(0.25*SR), L//3); y = x[:, :b].copy()
        while y.shape[1] < n: z = x[:, a:b].copy(); f = np.sin(np.linspace(0, math.pi/2, xf)); y[:, -xf:] = y[:, -xf:]*np.cos(np.linspace(0, math.pi/2, xf))+z[:, :xf]*f; y = np.concatenate([y, z[:, xf:]], 1)
        x = y
    return x[:, :n]
def fx(k): return np.load(f"{NT}/{k}.npy").T.astype(np.float32)
def lufs(x):
    import pyloudnorm as pl; return pl.Meter(SR).integrated_loudness(x.T.astype(np.float64))
def limit(x, ceil=-1.0, look=0.004, rel=0.10):
    from scipy.ndimage import maximum_filter1d, minimum_filter1d, uniform_filter1d
    c = db(ceil); u = np.max([np.abs(resample_poly(x, 4, 1, axis=1)[:, i::4][:, :x.shape[1]]).max(0) for i in range(4)], 0); g = np.minimum(1, c/np.maximum(u, 1e-9)); n = int(look*SR); g = minimum_filter1d(g, 2*n+1); a = math.exp(-1/(rel*SR)); o = np.empty_like(g); s = 1.0
    import numba as nb
    @nb.njit(cache=False)
    def run(g, o, a):
        s = 1.0
        for i in range(len(g)): s = g[i] if g[i] < s else a*s+(1-a)*g[i]; o[i] = s
    run(g, o, a); o = uniform_filter1d(o, n); return (x*o).astype(np.float32)
def comp(x, th=-18, ratio=3.0, att=0.01, rel=0.15, mk=0.0, key=None):
    k = x if key is None else key; e = np.sqrt((k**2).mean(0)+1e-12); import numba as nb
    @nb.njit(cache=False)
    def fol(e, a, r):
        o = np.empty_like(e); s = 0.0
        for i in range(len(e)): c = a if e[i] > s else r; s = c*s+(1-c)*e[i]; o[i] = s
        return o
    l = 20*np.log10(fol(e, math.exp(-1/(att*SR)), math.exp(-1/(rel*SR)))+1e-9)+3; g = -np.maximum(0, l-th)*(1-1/ratio); return (x*db(g+mk)).astype(np.float32)
