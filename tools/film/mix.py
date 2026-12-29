"""整片混音：录音（USC 光学音效库，CC0）＋合成的冲击、低频 ＋ 配音 ＋ 配乐 → 48k 立体声。
用法：FILM=… audio/venv/bin/python mix.py [out.wav] [stems=1] [nomus=1]
每个声音都按画面时间摆（整片秒数），老录音又干又扁，所以爆炸、火炮都是：合成的尖锋 + 重新包络过的录音 + 往下滑的低频 + 沙漠里的回声"""
import os, sys, glob, math, json, numpy as np, soundfile as sf, soxr
from scipy.signal import butter, sosfilt, sosfiltfilt, fftconvolve, lfilter
F = os.environ["FILM"]; A = F+"/audio"; RAW = A+"/sfx/raw"; SR = 48000; T = 72.5; N = int(SR*(T+4))
BUS = {k: np.zeros((2, N), np.float32) for k in ("amb", "veh", "fx", "vox", "mus")}
_c = {}
# ---------- 小工具 ----------
def db(x): return 10**(x/20)
def flt(x, hp=None, lp=None, o=2):
    if hp: x = sosfilt(butter(o, hp, "high", fs=SR, output="sos"), x)
    if lp: x = sosfilt(butter(o, min(lp, SR*0.48), "low", fs=SR, output="sos"), x)
    return x.astype(np.float32)
def peq(x, f, g, q=0.9):
    a = db(g/2); w = 2*math.pi*f/SR; al = math.sin(w)/(2*q); b = [1+al*a, -2*math.cos(w), 1-al*a]; c = [1+al/a, -2*math.cos(w), 1-al/a]; return lfilter(np.array(b)/c[0], np.array(c)/c[0], x).astype(np.float32)
def rec(k, a=0, b=None, rate=1.0, hp=30, lp=None):
    """一段录音（单声道）；rate<1 又慢又低"""
    if k not in _c:
        f = sorted(g for g in glob.glob(RAW+"/*.wav") if os.path.basename(g).startswith(k) or k in os.path.basename(g)); assert f, k; x, r = sf.read(f[0], dtype="float32"); _c[k] = (x.mean(1) if x.ndim > 1 else x, r)
    x, r = _c[k]; x = x[int(a*r):None if b is None else int(b*r)]; y = soxr.resample(x, r*rate, SR); return flt(y, hp, lp)
def nz(x, d=0.0, pct=99.9): return (x*db(d)/(np.percentile(np.abs(x), pct)+1e-9)).astype(np.float32)      # 峰值归一
def rn(x, d=-20.0): return (x*db(d)/(np.sqrt((x**2).mean())+1e-9)).astype(np.float32)      # 响度归一
def fade(x, i=0.01, o=0.05): x = np.array(x, np.float32); a = max(1, int(i*SR)); b = max(1, int(o*SR)); w = np.ones(x.shape[-1], np.float32); a = min(a, len(w)); b = min(b, len(w)); w[:a] *= np.sin(np.linspace(0, math.pi/2, a))**2; w[-b:] *= np.cos(np.linspace(0, math.pi/2, b))**2; return x*w
def tt(d): return np.arange(int(d*SR))/SR
def dec(x, tau, hold=0.0): t = np.arange(x.shape[-1])/SR; return (x*np.exp(-np.maximum(t-hold, 0)/tau)).astype(np.float32)
def shape(x, pts): p = np.array(pts, float); return (x*np.interp(np.arange(x.shape[-1])/SR, p[:, 0], p[:, 1])).astype(np.float32)      # 按折线（线性幅度）改响度
def noise(d, seed=0): return np.random.RandomState(seed).randn(int(d*SR)).astype(np.float32)
def sat(x, g=2.0): return (np.tanh(x*g)/np.tanh(g)).astype(np.float32)
def loop(x, d, xf=0.6):
    """接成 d 秒长：首尾交叉淡化"""
    n = int(d*SR); k = int(min(xf*SR, len(x)*0.3)); y = np.zeros(n+len(x)+k, np.float32); p = 0; w = np.sin(np.linspace(0, math.pi/2, k)); q = np.array(x); q[:k] *= w; q[-k:] *= w[::-1]
    while p < n: y[p:p+len(q)] += q; p += len(q)-k
    return y[:n]
def env(pts, d=T, t0=0.0):
    """折线包络（分贝）[(秒, dB)…] → 线性增益"""
    t = np.arange(int(d*SR))/SR+t0; p = np.array(pts, float); return (10**(np.interp(t, p[:, 0], p[:, 1])/20)).astype(np.float32)
def pan(x, p=0.0, w=0.0, seed=1):
    """单声道 → 立体声。p 左右 −1～1；w 宽度（把两边弄得不一样，低频不动）"""
    if x.ndim == 2: return x
    a = (np.clip(p, -1, 1)+1)*math.pi/4; L, R = np.cos(a), np.sin(a); y = np.stack([x*L, x*R]).astype(np.float32)*1.2
    if w > 0: r = np.random.RandomState(seed); n = int(0.018*SR); h = r.randn(2, n)*np.exp(-np.arange(n)/(0.005*SR)); h /= np.sqrt((h**2).sum(1, keepdims=True)); s = flt(x, 220); y = y*(1-0.45*w)+np.stack([fftconvolve(s, h[i])[:len(x)] for i in (0, 1)]).astype(np.float32)*0.62*w
    return y
def put(b, x, t, g=0.0, p=0.0, w=0.0, seed=1):
    y = pan(x, p, w, seed)*db(g); i = int(round(t*SR)); a = max(0, -i); i = max(0, i); n = min(y.shape[1]-a, N-i)
    if n > 0: BUS[b][:, i:i+n] += y[:, a:a+n]
def ir(kind, seed=3):
    if ("ir", kind) in _c: return _c["ir", kind]
    r = np.random.RandomState(seed)
    if kind == "desert":      # 空旷沙漠：没有近处的墙，只有几百米外沙脊弹回来的几下闷响和很长的尾巴
        n = int(4.2*SR); t = np.arange(n)/SR; h = np.zeros((2, n));
        for q in range(2):
            x = r.randn(n); lo = flt(x, 45, 420); mi = flt(r.randn(n), 420, 1500); h[q] = lo*np.exp(-t/1.15)*0.9+mi*np.exp(-t/0.55)*0.5; h[q] *= np.interp(t, [0, 0.05, 0.22, 0.6, 4.2], [0, 0.15, 0.8, 1, 0.6])
            for d_, g_ in ((0.34, 7), (0.61, 5.5), (0.98, 4), (1.55, 2.6)): i = int((d_+r.uniform(-0.03, 0.03))*SR); m = int(0.09*SR); h[q, i:i+m] += flt(r.randn(m), 60, 900)*np.hanning(m)*g_*0.32
    elif kind == "cabin":      # 坦克里：小铁壳子，几个共振
        n = int(0.42*SR); t = np.arange(n)/SR; h = np.stack([sum(np.sin(2*math.pi*f*t+r.uniform(0, 6))*np.exp(-t/d_)*g for f, d_, g in ((118, 0.10, 1.0), (196, 0.085, .8), (333, 0.07, .7), (571, 0.05, .5), (940, 0.035, .35), (1630, 0.022, .2)))+r.randn(n)*np.exp(-t/0.055)*0.7 for _ in (0, 1)])
    else:      # hall：配乐、片名用的大空间
        n = int(3.6*SR); t = np.arange(n)/SR; h = np.stack([flt(r.randn(n), 90, 5200)*np.exp(-t/1.05)*np.interp(t, [0, 0.03, 0.09, 3.6], [0, .3, 1, 1]) for _ in (0, 1)])
    h = (h/np.sqrt((h**2).sum(1, keepdims=True))).astype(np.float32); _c["ir", kind] = h; return h
def wet(x, kind="desert", g=-10.0, lp=None):
    """只要混响那一份（立体声）"""
    y = x if x.ndim == 2 else np.stack([x, x]); h = ir(kind); z = np.stack([fftconvolve(y[i], h[i]) for i in (0, 1)]).astype(np.float32)*db(g); return flt(z, None, lp) if lp else z
def thump(f0=95, f1=30, d=0.9, tau=0.28, gl=0.07):
    """往下滑的低频"""
    t = tt(d); f = f1+(f0-f1)*np.exp(-t/gl); return (np.sin(2*math.pi*np.cumsum(f)/SR)*np.exp(-t/tau)*np.minimum(1, t/0.002)).astype(np.float32)
def crack(d=0.16, seed=0, hp=900, tau=0.012):
    """尖锋：前沿一毫秒，像鞭子抽一下"""
    x = noise(d, seed); t = tt(d); return nz(flt(x, hp, 15000)*(np.exp(-t/tau)+0.25*np.exp(-t/(tau*4)))*np.minimum(1, t/0.0006))
def grains(d, rate, seed=0, hp=1800, lp=9000, env_=None, big=0.0):
    """噼里啪啦落下来的沙石：一粒一粒"""
    r = np.random.RandomState(seed); n = int(d*SR); y = np.zeros(n+4000, np.float32); k = r.poisson(rate*d); T0 = np.sort(r.rand(k))*d
    for q in T0:
        m = int(r.uniform(0.002, 0.012)*SR*(1+big*2)); g = r.rand()**3*(1 if env_ is None else float(np.interp(q, *zip(*env_)))); f = r.uniform(0.5, 1.0); s = r.randn(m)*np.exp(-np.arange(m)/(m*0.25)); s = np.convolve(s, np.ones(max(1, int((1-f)*12+big*20)))/max(1, int((1-f)*12+big*20)), "same"); i = int(q*SR); y[i:i+m] += (s*g).astype(np.float32)
    return flt(y[:n], hp, lp)
# ---------- 爆炸、开炮 ----------
BODY = [("R09-52", .35, 5), ("R09-53", .15, 4), ("R11-53", 2.05, 5.5), ("R30-01", 1.8, 6), ("R30-06", 3.1, 7.5), ("R30-01", 14.2, 18.5), ("R28-38", 2.2, 6), ("G33-20", 1.0, 4), ("R30-06", 9.7, 14), ("EXPLReal_Large", .05, 4), ("R28-38", 16.0, 20), ("EXPLReal_Violent", .55, 5), ("R30-01", 20.2, 25), ("R11-54", 7.9, 13), ("R28-38", 22.0, 26), ("G33-18", 8.1, 13)]
OCT = [25, 60, 120, 250, 500, 1000, 2000, 4000, 8000, 16000]; NEAR = [-9, -5, -6, -9, -11, -13, -16, -20, -26]; FAR = [-6, -4, -6, -11, -17, -25, -35, -48, -62]
def eqm(x, prof, w=0.35, lim=16):
    """把一声的频谱掰到想要的样子（每个倍频程占多少）：老录音中频多、高低都缺"""
    n = len(x); m = min(n, int(w*SR)); X = np.abs(np.fft.rfft(x[:m]*np.interp(np.arange(m), [0, m*.7, m], [1, 1, 0])))**2; fr = np.fft.rfftfreq(m, 1/SR); e = np.array([X[(fr >= a) & (fr < b)].sum() for a, b in zip(OCT[:-1], OCT[1:])])+1e-12; g = np.clip(np.array(prof)-10*np.log10(e/e.sum()), -lim, lim); g -= g.mean(); f = np.fft.rfftfreq(n*2, 1/SR); c = np.log2(np.sqrt(np.array(OCT[:-1])*np.array(OCT[1:]))); G = np.interp(np.log2(np.maximum(f, 1)), c, g); return np.fft.irfft(np.fft.rfft(x, n*2)*db(G))[:n].astype(np.float32)
def mav(x, k): from scipy.ndimage import uniform_filter1d; return uniform_filter1d(np.asarray(x, np.float64), int(k), mode="constant")      # 滑动平均（快）
def top(y, w=0.05): return 10*math.log10(mav((y**2).mean(0) if y.ndim > 1 else y*y, w*SR).max()+1e-12)      # 最响的 50 毫秒
def event(parts, t, g, rel=-17, tlp=2600, drive=1.6, prof=None, bus="fx", d=5.0):
    """几层叠成一声：parts=[(声音, 晚几秒, 分贝, 左右, 宽)…]。g = 最响那 50 毫秒到多少分贝；rel = 沙漠回声比它低多少"""
    n = int(d*SR); Y = np.zeros((2, n), np.float32)
    for q, (x, o, a, p, w) in enumerate(parts): y = pan(x, p, w, q+int(t*10))*db(a); i = int(o*SR); m = min(n-i, y.shape[1]); Y[:, i:i+m] += y[:, :m]
    if prof is not None: Y = np.stack([eqm(c, prof) for c in Y])
    Y = Y/(np.percentile(np.abs(Y), 99.95)+1e-9); Y = np.tanh(Y*drive)/math.tanh(drive); Y *= db(g-top(Y)); put(bus, Y.astype(np.float32), t); W = wet(Y[:, :int(1.3*SR)], "desert", 0, tlp); put(bus, W*db(g+rel-top(W)), t+0.02)
def boom(t, size=1.0, dist=0.0, p=0.0, seed=0, g=0.0, sand_=True, wetg=0.0, bus="fx"):
    """爆炸。size 大小；dist 远近 0（脸上）～1（几公里外）：近的起手最重、收得快；远的没有尖锋、发闷、回声占得多"""
    k, a, b = BODY[seed % len(BODY)]; n = 1-dist; x = nz(rec(k, a, b, rate=(0.92-0.10*size)*(1+0.05*((seed*7) % 5-2)/2), hp=28)); tm = np.arange(len(x))/SR; f_ = 1+0.5*dist
    y = nz(flt(x, None, 260)*np.exp(-tm/(0.34*size*f_)))+nz(flt(x, 260, 2600)*np.exp(-tm/(0.17*size*f_)))*(0.8*n+0.2)+nz(flt(x, 2600)*np.exp(-tm/(0.07*size)))*0.7*n**2; B = nz(flt(noise(1.2, seed+500), 45, 500+1500*n)*np.exp(-tt(1.2)/(0.075*size*f_))*np.minimum(1, tt(1.2)/(0.0008+0.02*dist)))
    P = [(fade(y, 0.0008, 0.3), 0, 0, p, .5+.35*n), (B, 0, 1, p, .5), (thump(82+34*n, 27, 1.6*size, 0.26*size, 0.08), 0, 2, p*.4, 0)]
    if n > 0.4: P += [(crack(0.2, seed, 900, 0.008+0.006*size), 0, 2-14*dist, p, .35)]
    event(P, t, g-5-14*dist, -18+9*dist+wetg, 3400-2200*dist, 1.5+1.0*n, [a_*n+b_*dist for a_, b_ in zip(NEAR, FAR)], bus)
    if sand_ and n > 0.3: put(bus, fade(nz(grains(2.6*size, 210*n, seed, 1500 if n > 0.6 else 900, 9500, [(0, 0), (.25, .25), (.7, 1), (2.6*size, 0)], 0.3)), 0.1, 0.5), t+0.18, g-20-12*dist, p, 0.9, seed+2)
GUNS = [("R12-38", 1.22, 4), ("G33-05", 3.9, 7), ("R12-37", 6.2, 9), ("G33-05", 11.35, 14), ("R12-39", 3.0, 5.2), ("R12-36", 8.1, 11), ("R12-38", 5.47, 8), ("R12-36", 16.9, 20)]
def cannon(t, dist=0.0, p=0.0, seed=0, g=0.0, wetg=0.0):
    """125 毫米炮。近处先是一记炸裂的尖锋，然后胸口那一下，再是滚出去的回声"""
    k, a, b = GUNS[seed % len(GUNS)]; n = 1-dist; f_ = 1+0.6*dist; x = nz(rec(k, a, b, rate=0.86, hp=26)); tm = np.arange(len(x))/SR; y = nz(flt(x, None, 300)*np.exp(-tm/(0.20*f_)))+nz(flt(x, 300, 3000)*np.exp(-tm/(0.085*f_)))*(0.9*n+0.2)+nz(flt(x, 3000)*np.exp(-tm/0.035))*0.8*n**2
    B = nz(flt(noise(.8, seed+700), 60, 700+2600*n)*np.exp(-tt(.8)/(0.038*f_))*np.minimum(1, tt(.8)/(0.0005+0.015*dist))); P = [(fade(y, 0.0005, 0.25), 0, 0, p, .5), (B, 0, 3, p, .45), (thump(125, 31, 1.3, 0.19*f_, 0.045), 0, 3, p*.3, 0)]
    if n > 0.4: P += [(crack(0.14, seed+9, 1300, 0.005), 0, 4-16*dist, p, .3)]
    if n > 0.6: P += [(nz(flt(noise(0.9, seed), 160, 1400)*np.exp(-tt(0.9)/0.16)*np.minimum(1, tt(0.9)/0.03)), .03, -13, p, .9)]
    event(P, t, g-3-15*dist, -17+8*dist+wetg, 3800-2500*dist, 1.8+1.4*n, [a_*n+b_*dist for a_, b_ in zip(NEAR, FAR)])
def clank(t, g=-14.0, p=0.0, which=0, rate=0.8, lp=None, kind=None):
    k, a, b = [("R16-31", .30, .60), ("R16-31", .60, 1.0), ("R08-55", 1.0, 1.14), ("R08-55", 2.6, 3.4), ("R08-55", 4.25, 4.85), ("R08-55", 5.5, 6.1), ("R16-31", 1.53, 2.3), ("R08-55", 6.2, 7.0), ("R15-07", .0, .9)][which % 9]; x = fade(nz(rec(k, a, b, rate, 60, lp)), 0.001, 0.08); put("fx", x, t, g, p, 0.3, which)
    if kind: put("fx", wet(x, kind, g-9), t)
def whoosh(t, d=1.0, f0=300, f1=2400, g=-14.0, p0=-0.6, p1=0.6, seed=0, peak=0.55):
    """掠过的风声：带通噪声扫频，中间最响"""
    n = int(d*SR); x = noise(d, seed); tm = np.linspace(0, 1, n); bands = np.geomspace(max(60, f0*0.5), min(14000, f1*2), 9); y = np.zeros(n); c = np.interp(tm, [0, peak, 1], [f0, f1, f0*0.8])
    for lo, hi in zip(bands[:-1], bands[1:]): m = math.sqrt(lo*hi); y += flt(x, lo, hi)*np.exp(-(np.log(m/c)/0.55)**2)
    y *= np.interp(tm, [0, peak*0.7, peak, 1], [0, .35, 1, 0])**1.6; put("fx", fade(nz(y), 0.01, 0.05), t, g, np.linspace(p0, p1, n), 0.5, seed)
def beep(t, f=1850, d=0.07, g=-26.0, p=0.0): x = np.sin(2*math.pi*f*tt(d))+0.25*np.sin(4*math.pi*f*tt(d)); put("fx", fade(x.astype(np.float32), 0.003, 0.012), t, g, p)
# ---------- 配音 ----------
def say(f, t, g=0.0, kind="room", p=0.0, cut=None, gap=None, speed=1.0, rate=1.0):
    """kind：vo 旁白 / tank 车内对讲 / radio 电台。cut=(a,b) 只取这一段；gap=[(a,b,留多长)] 缩短停顿"""
    x, r = sf.read(f"{A}/vo/{f}.wav", dtype="float32"); x = x.mean(1) if x.ndim > 1 else x
    if gap:
        for a, b, k in sorted(gap, reverse=True): i, j = int(a*r), int(b*r); m = int(k*r); q = int(0.012*r); y1, y2 = x[:i+m].copy(), x[j:].copy(); y1[-q:] *= np.linspace(1, 0, q); y2[:q] *= np.linspace(0, 1, q); x = np.concatenate([y1, y2])
    if cut: x = x[int(cut[0]*r):int(cut[1]*r)]
    if speed != 1: import librosa; x = librosa.effects.time_stretch(x, rate=speed)
    x = soxr.resample(x, r*rate, SR); x = flt(x, 75); lv = np.sqrt(np.abs(mav(x*x, 2400))); act = lv > 0.12*lv.max(); x = x*db(-17)/(np.sqrt((x[act]**2).mean())+1e-9)
    e = np.sqrt(np.abs(mav(x*x, 720)))+1e-6; gr = np.minimum(1, (db(-17)/e)**0.45); x = x*mav(gr, 960)*1.25      # 压一压，小声的字听得清
    if kind == "vo": x = peq(peq(peq(x, 160, 2.0, 0.8), 3600, 2.5, 0.8), 380, -2, 1); y = pan(fade(x.astype(np.float32), 0.004, 0.02), 0)+wet(x, "hall", -30)[:, :len(x)]
    elif kind == "tank": z = flt(x, 210, 5200); z = peq(z, 1800, 4, 0.7); z = sat(z*1.5, 1.8)*0.72; y = pan(fade(z, 0.004, 0.02), p)+wet(z, "cabin", -15)[:, :len(z)]; y += pan(flt(noise(len(z)/SR, 5), 300, 4000)*db(-52), p)
    else:      # radio：窄带、削波、底噪、按键声，信号还会轻微起伏
        z = flt(x, 420, 3100, 4); z = sat(z*3.2, 2.4)*0.42; z = peq(flt(z, 380, 3300, 4), 1500, 5, 0.8); n0 = len(z); pad = int(0.10*SR); z = np.concatenate([np.zeros(pad), z, np.zeros(int(0.12*SR))]); nz_ = flt(noise(len(z)/SR, 7), 500, 3000)*db(-37); fl = 1-0.10*np.abs(np.interp(np.arange(len(z)), np.arange(0, len(z)+SR, 1700), np.random.RandomState(4).randn(len(np.arange(0, len(z)+SR, 1700))))); z = z*fl+nz_; q = int(0.022*SR); z[:q] += flt(noise(0.03, 8), 700, 3200)[:q]*np.hanning(q)*0.35; w = int(0.055*SR); z[-w:] = flt(noise(0.06, 9), 500, 3300)[:w]*np.linspace(1, 0, w)*0.16; y = pan(fade(z.astype(np.float32), 0.002, 0.004), p); t -= 0.10
    put("vox", y, t, g); return t+y.shape[1]/SR
def lufs(x):
    """整段响度（BS.1770，带门限）和 3 秒短时响度曲线"""
    b1, a1 = [1.53512485958697, -2.69169618940638, 1.19839281085285], [1, -1.69065929318241, 0.73248077421585]; b2, a2 = [1, -2, 1], [1, -1.99004745483398, 0.99007225036621]; y = lfilter(b2, a2, lfilter(b1, a1, x)); p = (y**2).sum(0); c = np.concatenate([[0], np.cumsum(p, dtype=np.float64)]); w, h = int(.4*SR), int(.1*SR); i = np.arange(0, len(p)-w, h); m = (c[i+w]-c[i])/w; l = -0.691+10*np.log10(m+1e-12); g = l > -70; r = -0.691+10*np.log10(m[g].mean())-10; g &= l > r; w = 3*SR; i = np.arange(0, len(p)-w, SR//2); return -0.691+10*np.log10(m[g].mean()), -0.691+10*np.log10((c[i+w]-c[i])/w+1e-12)
def limit(x, ceil=-1.2, look=0.004, rel=0.09):
    """先行限幅：峰值不超过 ceil"""
    c = db(ceil); pk = np.abs(x).max(0); u = soxr.resample(x.T, SR, SR*4); pk4 = np.abs(u).max(1); n = min(len(pk), len(pk4)//4); pk[:n] = np.maximum(pk[:n], pk4[:n*4].reshape(n, 4).max(1)); g = np.minimum(1, c/np.maximum(pk, 1e-9)); from scipy.ndimage import minimum_filter1d, uniform_filter1d; k = int(look*SR); g = minimum_filter1d(g, 2*k+1); a = math.exp(-1/(rel*SR)); y = np.empty_like(g); s = 1.0
    import numba
    @numba.njit
    def run(g, a):
        y = np.empty_like(g); s = 1.0
        for i in range(len(g)): s = g[i] if g[i] < s else a*s+(1-a)*g[i]; y[i] = s
        return y
    g = uniform_filter1d(run(g.astype(np.float64), a), k); return (x*g).astype(np.float32), 20*np.log10(g.min())
# ---------- 整片 ----------
HITS = [(55.72, -.62), (56.04, -.30), (56.22, -.05), (56.54, .12), (56.84, .38), (57.12, .58), (57.40, .76), (57.67, -.45)]
def amb():
    w = loop(rec("G55-13", 10.5, 63, hp=70, lp=5200), T); w2 = loop(rec("G56-14", 5, 110, hp=90, lp=6500), T); w3 = loop(rec("R22-11", 9.3, 47, hp=60, lp=3800), T)
    lv = [(0, -60), (0.5, -23), (4.9, -23), (5.05, -31), (9.4, -31), (9.6, -22), (14.45, -23), (14.55, -70), (18.45, -70), (18.55, -31), (41.7, -33), (42.1, -19), (44.8, -19), (48.4, -30), (50.4, -36), (52.9, -70), (55.4, -70), (55.5, -33), (61.3, -34), (62.2, -21), (68, -21), (70, -25), (72.3, -70), (T, -90)]
    e = env(lv); put("amb", rn(w, 0)*e, 0, 0, -.25, .9, 2); put("amb", rn(w2, 0)*e, 0, -4, .35, .9, 3); put("amb", rn(w3, 0)*env([(0, -70), (.8, -30), (4.9, -30), (5, -70), (9.5, -70), (9.7, -27), (14.4, -28), (14.5, -80), (41.8, -80), (42.4, -25), (46.4, -29), (48, -80), (61.5, -80), (62.5, -28), (68, -28), (72, -80), (T, -90)]), 0, 0, 0, 1, 4)
    r = np.random.RandomState(5); s = flt(noise(T, 6), 3200, 10500); m = np.interp(np.arange(len(s)), np.arange(0, len(s)+SR, SR//3), np.convolve(r.rand(T.__int__()*3+8), np.ones(3)/3, "same")[:len(np.arange(0, len(s)+SR, SR//3))]); put("amb", rn(s, 0)*(m**2.2).astype(np.float32)*env([(0, -80), (1, -37), (4.9, -38), (5, -80), (9.5, -80), (10, -36), (14.4, -37), (14.5, -80), (41.9, -80), (42.6, -33), (46.2, -36), (47, -80), (61.5, -80), (63, -35), (71, -37), (72.2, -80), (T, -90)]), 0, 0, .1, 1, 7)      # 细沙贴着地面跑的沙沙声
    q = loop(rec("G10-06", 3, 30, rate=0.7, hp=40, lp=900), 4.2); put("amb", fade(rn(q, -30), 0.02, 0.03), 14.5, 0, 0, .6)      # 炮长镜那段：车里的风扇、电流
    x = flt(noise(4.1, 11), 900, 5200)*db(-52); put("amb", fade(x, .02, .03), 14.5, 0, 0, .8); put("amb", fade((np.sin(2*math.pi*100*tt(4.0))*.5+np.sin(2*math.pi*400*tt(4.0))*.18).astype(np.float32)*db(-40), .02, .03), 14.5)
def veh():
    near = loop(rec("VEHMil_Army_tank", 10.5, 50, rate=.80, hp=30, lp=7000), T); far = loop(rec("G15-26", 11, 200, rate=.72, hp=30, lp=700), T); trk = loop(rec("G15-24", 10, 45, rate=.86, hp=180, lp=8500), T); trk2 = loop(rec("G15-23", 12, 97, rate=.80, hp=120, lp=6000), T); idle = loop(rec("G15-20", 30, 75, rate=.78, hp=30, lp=2600), T)
    sub = flt(noise(T, 21), 28, 85)*(1+.5*np.sin(2*math.pi*np.cumsum(23+2*np.sin(tt(T)*.7))/SR)).astype(np.float32)      # 大柴油机压在胸口的那一层
    put("veh", rn(far, 0)*env([(0, -70), (.8, -25), (4.9, -22), (5.0, -60), (9.4, -60), (9.55, -20), (14.4, -22), (14.5, -70), (31.7, -70), (31.8, -21), (33.5, -16), (35.7, -14), (35.8, -19), (38.6, -17), (38.7, -26), (41.8, -26), (42.2, -28), (46, -25), (47.5, -60), (61.4, -60), (62, -26), (67.5, -28), (68.2, -70), (T, -90)]), 0, 0, .1, .8, 11)
    put("veh", rn(trk2, 0)*env([(0, -70), (1, -33), (4.95, -30), (5, -70), (9.5, -70), (9.6, -27), (14.4, -30), (14.5, -70), (31.8, -70), (32.5, -30), (35.7, -25), (35.8, -19), (38.6, -15), (38.7, -70), (41.8, -70), (42.5, -36), (46.2, -31), (47, -80), (61.4, -80), (62.2, -34), (67.5, -35), (68, -80), (T, -90)]), 0, 0, -.1, .9, 12)
    put("veh", rn(near, 0)*env([(0, -80), (4.95, -80), (5.0, -21), (5.22, -20), (5.5, -12), (6.45, -12), (6.52, -24), (7.95, -24), (8.02, -19), (8.35, -17), (8.6, -9), (9.45, -9), (9.55, -80), (18.5, -80), (18.55, -15), (19.2, -17), (19.75, -24), (20.7, -24), (20.8, -20), (21.1, -13), (22.6, -14), (23.7, -18), (23.8, -25), (25.7, -25), (25.8, -23), (26.5, -25), (26.6, -80), (35.8, -80), (36.2, -22), (38.6, -17), (38.7, -80), (58.4, -80), (58.5, -16), (59.2, -10), (61.2, -11), (61.6, -80), (T, -90)]), 0, 0, .05, .55, 13)
    put("veh", rn(trk, 0)*env([(0, -80), (5.2, -80), (5.35, -16), (5.7, -11), (6.45, -11), (6.5, -80), (8.35, -80), (8.6, -15), (9.45, -14), (9.52, -80), (18.5, -80), (18.55, -16), (19.6, -18), (19.8, -80), (20.8, -80), (21, -17), (22.8, -18), (23.6, -40), (23.75, -80), (35.8, -80), (36.3, -20), (38.6, -16), (38.67, -80), (58.45, -80), (59, -15), (61.2, -14), (61.5, -80), (T, -90)]), 0, 0, -.1, .8, 14)
    put("veh", rn(idle, 0)*env([(0, -80), (5, -80), (6.5, -80), (6.55, -22), (7.95, -22), (8.0, -80), (19.7, -80), (19.9, -25), (20.7, -25), (20.75, -80), (23.75, -80), (23.8, -20), (25.7, -20), (26.55, -22), (26.62, -80), (38.65, -80), (38.7, -20), (41.7, -21), (42.2, -31), (46.4, -34), (48, -80), (T, -90)]), 0, 0, 0, .6, 15)
    put("veh", rn(sub, 0)*env([(0, -80), (1, -32), (5, -30), (5.3, -20), (6.4, -20), (6.5, -30), (8.3, -28), (8.6, -17), (9.45, -17), (9.6, -30), (14.4, -32), (14.5, -36), (18.4, -34), (18.6, -23), (19.6, -26), (20.8, -24), (22.8, -23), (26.5, -30), (26.6, -80), (31.8, -80), (33, -25), (35.7, -20), (38.6, -18), (38.7, -30), (41.8, -31), (42.4, -80), (58.4, -80), (58.6, -21), (59.3, -16), (61.2, -17), (61.5, -80), (T, -90)]), 0, 0, 0, .2, 16)
    # 发动机轰油门：起步、排气、倒车、冲锋
    for t, a, b, g, r, p in ((5.18, 2.0, 4.0, -13, .84, .1), (8.28, 4.0, 6.2, -9, .80, 0), (20.82, 6.0, 9.4, -13, .80, .05), (58.55, .6, 4.0, -10, .82, -.1)): put("veh", fade(nz(rec("VEHMil_Army_tank", a, b, r, 32, 8000)), .08, .5), t, g, p, .6, int(t))
    # 车里：闷着的发动机
    x = loop(rec("G15-20", 11, 29, rate=.74, hp=30, lp=380), 4.0); put("veh", fade(rn(x, -21), .01, .02), 14.5, 0, 0, .4); put("veh", wet(rn(x, -30), "cabin", -4), 14.5)
    # 履带板、负重轮：特写里一块一块砸过去
    r = np.random.RandomState(9)
    for t0, t1, v0, v1, g in ((5.4, 6.48, 5, 11, -21), (8.7, 9.48, 7, 13, -26), (58.7, 61.2, 9, 15, -27)):
        t = t0
        while t < t1: clank(t, g+r.uniform(-4, 2), r.uniform(-.4, .4), r.choice([0, 2, 5, 7]), r.uniform(.55, .8), 5200); t += 1/np.interp(t, [t0, t1], [v0, v1])*r.uniform(.8, 1.2)
    # 液压、炮塔电机
    for t, d, a, g, r_, p in ((6.55, 1.35, 8.6, -17, .82, .15), (14.55, 2.1, 10.0, -27, .62, 0), (23.78, 1.55, 19.6, -14, .72, 0), (50.48, .75, 21.5, -17, .9, 0)): x = fade(nz(rec("MOTRSrvo", a, a+d*r_, r_, 110, 7500)), .12, .18); put("veh", x, t, g, p, .4, 3); put("veh", fade(nz(flt(rec("R21-36", 10, 10+d*.9, .9), 90, 2600)), .15, .2), t, g-7, p, .4)
    for t, g in ((6.52, -21), (7.92, -20), (25.36, -13), (25.50, -20)): clank(t, g, 0, 2, .55, 3800)
def action():
    # --- 炮长镜
    whoosh(16.80, .30, 500, 3800, -23, -.2, .2, 31, .6); clank(16.84, -24, 0, 0, 1.3, 6000, "cabin"); clank(16.98, -27, .1, 1, 1.5, 7000, "cabin"); beep(17.28, 1320, .05, -30); beep(17.36, 1760, .16, -29)
    for q in (17.45, 17.53, 17.66): clank(q, -20-(q-17.45)*22, .2, 4, .6, 3000, "cabin")
    put("fx", thump(70, 34, .6, .16, .06), 17.45, -13); put("fx", fade(nz(rec("R16-30", 3.7, 4.5, .8, 300, 4200)), .05, .3), 17.42, -27, .1, .4)
    # --- 二号车中弹
    whoosh(18.80, .27, 700, 5200, -19, .5, .25, 32, .9); boom(19.05, 1.05, .10, .28, 0, 1.0); clank(19.09, -10, .3, 8, .6, 5000); clank(19.62, -17, .45, 7, .55, 4200)
    put("fx", fade(nz(rec("G33-16", 3.3, 6.5, .85, 500, 7000)), .1, 1.2), 19.25, -21, .3, .7)
    # --- 弹着、烟幕弹
    whoosh(20.84, .24, 800, 4800, -21, -.6, -.4, 33, .9); boom(21.06, .8, .32, -.42, 1, -2); whoosh(22.12, .24, 800, 4800, -21, .6, .5, 34, .9); boom(22.34, .85, .28, .46, 2, -1.5)
    for i in range(8):
        t = 21.15+i*.021; p = -.35+.1*i; put("fx", fade(nz(flt(noise(.16, 40+i), 140, 1600)*np.exp(-tt(.16)/.028)), .001, .03), t, -15, p, .3, i); put("fx", thump(150, 60, .2, .05, .03), t, -17, p); t2 = 21.61+(i*.37 % 1)*.42; put("fx", fade(nz(flt(noise(.3, 60+i), 260, 5200)*np.exp(-tt(.3)/.035)), .0008, .05), t2, -17-(i % 3), p*1.6, .5, i); put("fx", wet(nz(flt(noise(.3, 60+i), 260, 2400)*np.exp(-tt(.3)/.035)), "desert", -30), t2)
    put("fx", fade(nz(rec("R17-01", 1, 4.2, .8, 700, 7000)), .25, 1.2), 21.75, -29, 0, .9, 5)
    # --- 还击：开炮前先抽空，再砸下来
    cannon(26.67, 0, .12, 0, 2.5, 1); clank(26.80, -17, -.1, 8, .5, 3500); put("fx", fade(nz(rec("GUNCano_Big_cannon", .25, 2.4, .9, 30, 5000)), .002, .8), 26.67, -9, .1, .6)
    put("fx", fade(grains(1.3, 260, 71, 1500, 9000, [(0, .2), (.2, 1), (1.3, 0)]), .02, .3), 26.75, -14, -.2, .9)
    # --- 慢镜头：炮弹出膛
    t = tt(2.05); put("fx", fade((np.sin(2*math.pi*(41+3*t)*t)*.7+np.sin(2*math.pi*(61.5-2*t)*t)*.35).astype(np.float32), .05, .08), 28.0, -13); put("fx", fade(nz(rec("GUNCano_Big_cannon", .25, 1.0, .34, 26, 1800)), .01, .5), 27.98, -10, 0, .8); put("fx", fade(nz(rec("R12-38", 1.22, 2.0, .30, 26, 1300)), .02, .6), 28.0, -12, 0, .8, 2)
    put("fx", fade(nz(rec("R16-31", 1.53, 2.3, .28, 200, 5200)), .15, .9), 28.35, -24, .25, .6); put("fx", fade(nz(rec("R16-31", .32, .6, .22, 240, 5200)), .02, .8), 28.55, -25, -.35, .6); whoosh(28.15, 1.75, 120, 620, -14, -.2, .7, 35, .75)
    for q in (28.35, 29.15): put("fx", thump(62, 36, .5, .10, .04), q, -10); put("fx", thump(55, 34, .5, .09, .04), q+.22, -14)
    # --- 命中、殉爆
    whoosh(30.0, .31, 900, 7000, -13, -.9, 0, 36, .95); put("fx", crack(.12, 80, 1600, .005), 30.30, -5, 0, .4); clank(30.30, -7, 0, 2, .62, 9000); clank(30.30, -8, 0, 8, .5, 5000); put("fx", thump(130, 45, .5, .11, .04), 30.30, -6); put("fx", fade(grains(.6, 420, 81, 3000, 14000, [(0, 1), (.6, 0)]), .001, .2), 30.31, -10, 0, 1)
    boom(30.52, 1.5, .02, 0, 3, 3.0, bus="fx"); put("fx", fade(shape(nz(rec("R09-60", 1, 4.0, .72, 40, 5200)), [(0, 0), (.12, 1), (.7, .8), (1.9, .35), (4.1, 0)]), .02, .5), 30.55, -9, 0, .9, 6)
    # --- 沙脊上的八辆：远处一门接一门
    for i, (q, p) in enumerate(((34.30, -.7), (34.70, .55), (34.95, -.25), (35.17, .8), (35.37, .1), (35.55, -.5))): cannon(q+.05, .72, p, i+1, 1.5)
    whoosh(34.62, .8, 500, 2600, -24, -.5, .8, 37, .7); whoosh(35.25, .7, 500, 3000, -22, .6, -.7, 38, .7)
    for i, (q, p) in enumerate(((36.37, .1), (37.27, -.6), (38.05, .62))): cannon(q, .38, p, i+2, .5)
    whoosh(36.70, .23, 900, 5200, -19, .2, .5, 39, .9); boom(36.91, .8, .22, .45, 4, -1)
    # --- 被压在坑里
    whoosh(39.03, .25, 900, 5000, -17, -.4, -.2, 40, .92); boom(39.27, .85, .30, -.10, 5, 0); whoosh(39.98, .25, 900, 5000, -16, .5, .3, 41, .92); boom(40.22, 1.0, .12, .42, 6, .5)
    put("fx", fade(grains(1.8, 330, 91, 2200, 11000, [(0, 0), (.3, 1), (1.8, 0)]), .02, .4), 40.35, -15, .1, 1)      # 沙子落在车顶上
    for q in (40.62, 40.77, 41.05): clank(q, -29, .3, 1, 1.5, 9000)
    # --- 没人回话：耳鸣、心跳
    t = tt(4.4); put("fx", (np.sin(2*math.pi*5230*t)*np.interp(t, [0, .25, 1.6, 4.4], [0, 1, .4, 0])).astype(np.float32), 40.75, -39, 0); h = nz(rec("HMNHart", 0, 6, .92, 30, 260))
    for q in (42.05, 42.98, 43.91, 44.8): put("fx", thump(58, 38, .4, .075, .03), q, -13); put("fx", thump(50, 34, .4, .065, .03), q+.25, -17)
    put("fx", fade(rn(rec("R18-23", 2, 6, 1, 500, 3200), -36), .3, .6), 41.95, 0, -.1, .3)
def air():
    # --- 歼-20 从头顶压过去：先是远处的尖啸，压低，再是整个天空裂开
    x = nz(rec("G09-23", 17.4, 27.5, .92, 40, 14000)); t = np.arange(len(x))/SR; k = int(np.argmax(mav(np.abs(x), 4800)))/SR; put("fx", fade(x, .8, 1.5), 48.70-k, 0, np.interp(t, [0, k-.6, k+.6, t[-1]], [.05, .05, -.1, -.1]), .5)
    y = nz(rec("R03-01", 4, 9, .85, 30, 9000)); k = int(np.argmax(mav(np.abs(y), 9600)))/SR; put("fx", fade(y, .4, 1.4), 48.78-k, -1, .1, .8, 7)
    n = noise(4.6, 101); t = tt(4.6); r = np.random.RandomState(6); cr = np.maximum(0, flt(noise(4.6, 102), 60, 700)); cr = nz(cr**2.2); e = np.interp(t, [0, 1.9, 2.25, 2.5, 3.2, 4.6], [0, .05, .5, 1, .45, .02]); put("fx", nz((flt(n, 30, 420)*.8+flt(cr, 90, 5200)*.9)*e), 46.35, 1.0, 0, .9, 8)      # 加力的撕裂声
    t = tt(2.45); put("fx", (np.sin(2*math.pi*np.cumsum(np.interp(t, [0, 2.1, 2.45], [2350, 2500, 1750]))/SR)*np.interp(t, [0, 1.6, 2.2, 2.45], [0, .3, 1, 0])**1.5).astype(np.float32)*.6+flt(noise(2.45, 104), 2100, 2900)[:len(t)]*np.interp(t, [0, 2.2, 2.45], [0, .5, 0]).astype(np.float32), 46.35, -31, 0, .5)
    put("fx", thump(70, 24, 1.8, .55, .12), 48.72, -3); put("fx", wet(nz(flt(noise(.9, 105), 40, 900)*np.exp(-tt(.9)/.25)), "desert", -9), 48.8); put("fx", fade(grains(2.0, 240, 106, 1800, 9000, [(0, 0), (.4, 1), (2, 0)]), .1, .6), 48.95, -20, 0, 1)
    # --- 弹舱：跟着飞机走，风声和发动机，四声脱钩
    x = loop(rec("G10-05", 3, 41, .78, 40, 3600), 2.6); put("fx", fade(rn(x, -20), .03, .05), 50.40, 0, 0, .8); x = loop(rec("R02-20", 4, 18, .8, 40, 2200), 2.6); put("fx", fade(rn(x, -25), .03, .05), 50.40, 0, 0, .8, 3); put("fx", fade(flt(noise(2.6, 107), 700, 6000)*db(-30), .03, .05), 50.40, 0, 0, 1)
    for i, q in enumerate((51.32, 51.56, 51.80, 52.04)): p = (-.12, .12)[i % 2]; clank(q, -9, p, 2, .62, 7000); clank(q+.012, -13, p, 8, .7, 5000); put("fx", thump(120, 50, .3, .07, .03), q, -11, p); put("fx", fade(nz(rec("R17-01", 1+i, 1.5+i, 1, 900, 9000)), .004, .3), q+.02, -21, p, .4); whoosh(q+.10, .9, 420, 160, -23, p, p*3, 50+i, .25)
    # --- 武直-10
    x = loop(rec("G36-20", 30, 39, .86, 35, 7500), 2.7); y = loop(rec("G36-22", 7, 50, .80, 35, 6000), 2.7); e = np.interp(tt(2.7), [0, .1, 1.3, 2.7], [.0, .55, 1, 1]).astype(np.float32); t = tt(2.7); ph = 2*math.pi*np.cumsum(np.full(len(t), 13.6))/SR; ch = (np.maximum(0, np.sin(ph))**6).astype(np.float32); put("fx", rn(x, 0)*e, 52.88, -10, .25, .6, 5); put("fx", rn(y, 0)*e, 52.88, -13, -.45, .6, 6); put("fx", nz(flt(noise(2.7, 111), 45, 520)*ch)*e, 52.88, -6, .15, .5, 7)      # 桨叶一下一下拍空气
    for h in (0, 1):
        for i in range(8):
            q = 54.42+.06*h+.12*i; p = (.34, -.38)[h]
            if q > 55.42: break
            s = 120+h*20+i; put("fx", crack(.09, s, 900, .007), q, -8-3*h, p, .3, s); d = .9; tm = tt(d); w_ = flt(noise(d, s+300), 240, 7000)*np.interp(tm, [0, .015, .12, d], [0, 1, .55, 0])**1.3; put("fx", nz(w_), q, -7-3*h, p*np.interp(tm, [0, d], [1, 2.2]), .5, s); put("fx", thump(140, 60, .3, .06, .04), q, -9-3*h, p)
    put("fx", fade(nz(rec("FRWKComr", 15, 17.2, .8, 300, 9000)), .02, .6), 54.45, -17, .1, .9)
    # --- 沙脊连环爆炸
    for i, (q, p) in enumerate(HITS): boom(q, 1.15+.25*(i % 3 == 0), .16+.05*(i % 3), p, i+7, -.5+(1.2 if i in (0, 7) else 0))
    put("fx", fade(rn(rec("R29-03", .5, 6, .8, 28, 260), -17), .4, 2.0), 55.8, 0, 0, .7)
    # --- 冲锋
    boom(58.97, 1.0, .24, -.55, 2, 0); boom(60.47, 1.05, .30, -.5, 9, 0); cannon(60.04, .06, .15, 4, 1.5)
    # --- 日落回家：两架直升机从太阳前面飞过去
    x = loop(rec("G36-12", 30, 38, .82, 40, 1500), 6.4); put("fx", rn(x, 0)*np.interp(tt(6.4), [0, .6, 3.0, 5.0, 6.4], [0, .35, 1, .6, 0]).astype(np.float32), 61.5, -29, np.interp(tt(6.4), [0, 6.4], [-.5, .6]), .7)
    # --- 片名
    put("fx", thump(64, 27, 2.6, .8, .2), 68.12, -5); put("fx", wet(nz(flt(noise(.5, 131), 60, 1500)*np.exp(-tt(.5)/.07)), "hall", -9), 68.12); whoosh(67.35, .85, 160, 1400, -20, 0, 0, 55, .93); put("fx", thump(52, 30, 1.4, .4, .08), 69.35, -13); put("fx", thump(48, 32, 1.0, .25, .06), 70.10, -17)
VO = dict(cz01="cz01_1", cz03="cz03_0", ly01="ly01_0", pz01="pz01_0", cz04="cz04_0", cz05="cz05_0", eh01="eh01_r3", cz06="cz06_r3", pz02="pz02_0", cz07="cz07k_r3", pz03="pz03_0", pz04="pz04_r3", cz08="cz08_0", cz09="cz09_0", pz05="pz05_r2", ly02="ly02_r5", cz10="cz10_0", cz11="cz11_0", cz12="cz12_0")
def voice():
    """返回每句的起止（字幕用）"""
    S = {}
    def go(k, t, **o): f = o.pop("f", VO[k]); S[k] = (round(t, 2), round(say(f, t, **o), 2))
    go("cz01", 1.25, kind="vo", g=1); go("cz03", 8.95, kind="tank", p=-.05, g=0); go("ly01", 12.15, kind="radio", p=.12, g=-1); go("pz01", 14.72, kind="tank", p=.22, g=.5); go("cz04", 17.12, kind="tank", p=-.12, g=3)
    go("cz05", 19.40, kind="tank", p=-.08, g=4.5, gap=[(.66, .96, .16), (1.60, 1.87, .16)]); go("eh01", 21.42, kind="radio", p=.25, g=1); go("cz06", 23.78, kind="tank", p=-.08, g=2, gap=[(.82, 1.17, .14), (1.64, 1.81, .10)]); go("pz02", 25.80, kind="tank", p=.2, g=2.5, cut=(.09, .50)); go("cz07", 26.12, kind="tank", p=-.08, g=4, cut=(.07, .66))
    go("pz03", 32.20, kind="tank", p=.2, g=.5); go("pz04", 33.95, kind="tank", p=.2, g=1); go("cz08", 36.30, kind="tank", p=-.08, g=2, gap=[(.54, 1.0, .34)]); go("cz09", 38.75, kind="tank", p=-.05, g=2.5, gap=[(1.40, 1.77, .22)]); go("pz05", 42.85, kind="tank", p=.2, g=-3); go("ly02", 44.95, kind="radio", p=.05, g=1)
    go("cz10", 58.42, kind="tank", p=-.05, g=3.5, gap=[(.92, 1.19, .12)]); go("cz11", 61.95, kind="vo", g=1); go("cz12", 65.35, kind="vo", g=1); return S
MUS = dict(dawn="dawn_s2", fight="fight_s1", hero="hero_s1", dusk="dusk_s2")
def music():
    """每一段：配乐里的第几秒对准画面的第几秒（重拍卡在中弹、殉爆、掠过、片名上）"""
    J = A+"/mus/pick.json"; M = dict(MUS, **(json.load(open(J)) if os.path.exists(J) else {}))
    def cue(k, m0, t0, a, b, pts, lv=-20.0, tail=None):
        """m0 对准 t0，只用画面 a～b 秒这一段"""
        f = f"{A}/mus/{M[k]}.wav"
        if not os.path.exists(f): print("缺配乐", f); return
        x, r = sf.read(f, dtype="float32", start=max(0, int((m0+a-t0)*SR)), frames=int((b-a)*SR)); x = x.T; l = lufs(np.pad(x, ((0, 0), (0, SR))))[0]; x = x*db(lv-l)*env(pts, x.shape[1]/SR+0.01, a)[:x.shape[1]]; put("mus", fade(x, 0.004, 0.02), a)
        if tail is not None: put("mus", wet(x[:, -int(1.2*SR):], "hall", tail), b-1.2)
    cue("dawn", 11.93, 9.50, 0.0, 16.4, [(0, -40), (1.6, -4), (4.9, -3), (9.4, -2), (9.6, 0), (14.3, 0), (14.6, -9), (16.4, -40)], -19)
    cue("fight", 16.03, 19.05, 14.5, 19.04, [(14.5, -18), (15.3, -5), (17.4, -2), (19.0, 0)], -23)      # 低沉的铺垫
    cue("fight", 16.03, 19.05, 19.045, 26.60, [(19.04, 1), (20.2, 0), (26.6, 0)], -17)      # 二号车中弹，整个炸开；开炮前一刀切掉
    cue("fight", 24.03, 30.52, 30.515, 39.22, [(30.5, 1), (32.0, 0), (33.8, 0), (36.0, 1), (39.2, 1)], -17, -9)      # 殉爆那一下接着打
    cue("fight", 36.78, 40.22, 40.215, 41.75, [(40.2, 4), (41.3, 0), (41.75, -30)], -17, -4)      # 最后一记，和落在车边的那发一起
    h = json.load(open(A+"/mus/hero.json")) if os.path.exists(A+"/mus/hero.json") else dict(m0=16.0, end=28.5); cue("hero", h["m0"], 48.70, 45.6, 61.55, [(45.6, -40), (47.2, -10), (48.6, -4), (48.71, 1.5), (51.0, 0), (58.3, 0), (60.9, 0), (61.55, -40)], -14.5, -8)
    cue("dusk", 18.57, 68.12, 61.2, 72.5, [(61.2, -40), (62.4, -3), (67.4, -2), (68.1, 1), (71.0, 0), (72.4, -30)], -19)
def main(out, stems=False, nomus=False):
    amb(); veh(); action(); air(); S = voice(); (None if nomus else music()); json.dump(S, open(A+"/voice.json", "w"), ensure_ascii=False, indent=0); n = int(T*SR); B = {k: v[:, :n] for k, v in BUS.items()}
    # 老录音 6 千赫以上基本是空的：从中高频里长一点谐波出来，补上空气感（越响补得越多，平时不添噪声）
    for k, q in (("fx", 0.55), ("veh", 0.30)):
        b = sosfilt(butter(3, [1700, 5200], "band", fs=SR, output="sos"), B[k]); e = np.sqrt(np.maximum(mav((b**2).mean(0), 4800), 1e-12)); h = sosfilt(butter(4, [5600, 15500], "band", fs=SR, output="sos"), np.tanh(b/(e*1.4+1e-6))*e*np.minimum(1, e/db(-34))); B[k] = (B[k]+h*q*2.2).astype(np.float32)
    # 有人说话时，别的声音让一让：中频让得多，低频、高频让得少
    v = np.abs(B["vox"]).max(0); e = np.sqrt(np.abs(mav(v*v, 1440))); on = np.clip(e/db(-30), 0, 1); a = math.exp(-1/(.03*SR)); b = math.exp(-1/(.22*SR)); import numba
    @numba.njit
    def fol(x, a, b):
        y = np.empty_like(x); s = 0.0
        for i in range(len(x)): c = a if x[i] > s else b; s = c*s+(1-c)*x[i]; y[i] = s
        return y
    d = fol(on.astype(np.float64), a, b).astype(np.float32); X = np.zeros((2, n), np.float32); lp = butter(2, 260, "low", fs=SR, output="sos"); hp = butter(2, 5200, "high", fs=SR, output="sos")
    for k, (m, lh) in dict(amb=(4, 1), veh=(7, 2.5), fx=(8, 3), mus=(6, 3)).items(): x = B[k]; L = sosfiltfilt(lp, x).astype(np.float32); H = sosfiltfilt(hp, x).astype(np.float32); y = (L+H)*db(-lh*d)+(x-L-H)*db(-m*d); B[k] = y.astype(np.float32); X += B[k]
    # 开炮、殉爆前那一瞬间抽空，砸下来才重
    dip = env([(0, 0), (26.52, 0), (26.60, -16), (26.665, -16), (26.67, 0), (30.44, 0), (30.49, -12), (30.515, -12), (30.52, 0), (48.5, 0), (T, 0)]); X = X*dip[:n]+B["vox"]; X = sosfilt(butter(2, 24, "high", fs=SR, output="sos"), X).astype(np.float32); w = np.interp(np.arange(n)/SR, [0, .25, 71.95, 72.42, T], [0, 1, 1, 0, 0]); X = X*w.astype(np.float32); l, st = lufs(X); X = X*db(-14.5-l); X, gr = limit(np.tanh(X*.72)/.72); l, st = lufs(X); sf.write(out, X.T, SR, subtype="PCM_24")
    if stems: [sf.write(out[:-4]+"_"+k+".wav", x.T, SR, subtype="PCM_16") for k, x in B.items()]
    print("响度", round(l, 1), "LUFS，限幅最多压", round(gr, 1), "dB，峰", round(20*math.log10(np.abs(X).max()), 2)); print("短时", " ".join(f"{i*.5+1.5:.0f}:{v:.0f}" for i, v in enumerate(st) if i % 4 == 0)); print(S)
if __name__ == "__main__": k = [a for a in sys.argv[1:] if "=" not in a]; main(k[0] if k else A+"/mix.wav", "stems=1" in sys.argv, "nomus=1" in sys.argv)
