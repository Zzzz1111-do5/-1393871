"""总装：生产线 → 合盖全黑 → 炮管外侧 → 开火、跟飞、打中、全景 → 黑场片名。整条只有一镜，两处接头藏在黑场和炮口强光里。
EW=1920 python final.py [起拍 止拍 输出.mp4]      EW 可以小一点先看个大概"""
import os, sys, glob, math, subprocess, multiprocessing as mp, numpy as np, cv2
S = os.environ["S"]; sys.path.insert(0, S+"/code"); from pic import rexr, aces, tone; from look2 import grade, warp, W, H; import look2
BT = 2/3; B16 = 16; LINE0, DARK, GL0, FO0, BLK, END = 2*16, 33*16, 34*16, 44*16, 73*16, 82*16; FW = os.environ.get("FW", "1536")
def ss(x, a=0., b=1.): t = min(max((x-a)/(b-a), 0), 1); return t*t*(3-2*t)
def fit(f):
    """放大到成片尺寸，补一点锐度；出来都是 0～1"""
    f = f.astype(np.float32)/255 if f.dtype == np.uint8 else f.astype(np.float32)
    if f.shape[1] == W: return f
    if f.shape[1] > W: return cv2.resize(f, (W, H), interpolation=cv2.INTER_AREA)
    g = cv2.resize(f, (W, H), interpolation=cv2.INTER_LANCZOS4); return np.clip(g+(g-cv2.GaussianBlur(g, (0, 0), 1.1))*.42, 0, 1)
_c = {}
def get(kind, i):
    k = (kind, i)
    if k not in _c:
        if len(_c) > 12: _c.clear()
        p = f"{S}/take/{kind}/{i:04d}.exr"
        if not os.path.exists(p): return None
        C = rexr(p)["C"]
        if kind == "b": q = tone(C)
        else: q = aces(C*(1.0 if kind == "a" else 1.15))**(1/2.2)
        _c[k] = (np.clip(q, 0, 1)[..., ::-1]*255+.5).astype(np.uint8)
    return _c[k]
def seq(kind, i, n):
    """没渲的那几格用前后两格按光流补"""
    i = min(max(i, 0), n-1); f = get(kind, i)
    if f is not None: return f.astype(np.float32)/255
    a = next((j for j in range(i, -1, -1) if os.path.exists(f"{S}/take/{kind}/{j:04d}.exr")), None); b = next((j for j in range(i, n) if os.path.exists(f"{S}/take/{kind}/{j:04d}.exr")), None)
    if a is None or b is None: j = a if b is None else b; return get(kind, j).astype(np.float32)/255 if j is not None else np.zeros((H, W, 3), np.float32)
    return warp(get(kind, a), get(kind, b), (i-a)/(b-a))
# ---------------------------------------------------------------- 流水线里飞溅的火花：按那段真实机位算透视、虚实、拖影
class Sparks:
    """焊机、砂轮甩出来的火花：重力、落地弹一下；离焦的变成一颗颗光斑"""
    SRC = [(-1.21, -.77, (-.95, 1.1, .75), (1.0, -.9, .5), 420, 3.2), (-.33, 1.35, (-.9, .9, .85), (1.0, -.8, .35), 2100, 3.8), (4.0, 5.0, (1.75, 5.2, .75), (-1.0, -.6, .4), 900, 3.2), (7.2, 8.1, (-1.0, 6.6, .8), (1.0, -.5, .3), 700, 3.0), (14.05, 14.45, (-.16, 8.35, .36), (.9, -.7, .6), 800, 2.6), (17.3, 18.2, (1.2, 12.6, .8), (-.8, -.8, .3), 900, 3.0)]
    def __init__(s):
        z = np.load(S+"/tex/linecam.npz"); s.M, s.L = z["M"], z["L"]; r = np.random.RandomState(6); P, V, T0, LF, SZ = [], [], [], [], []
        for a, b, p, d, n, v in s.SRC: d = np.array(d, float); d /= np.linalg.norm(d); q = d+r.randn(n, 3)*.46; q /= np.linalg.norm(q, axis=1)[:, None]; P.append(np.array(p)+r.randn(n, 3)*.012); V.append(q*(v*r.uniform(.15, 1.35, n))[:, None]); T0.append(a+(b-a)*r.rand(n)**1.0); LF.append(r.uniform(.25, 1.15, n)); SZ.append(np.clip(r.lognormal(math.log(.0011), .45, n), .0005, .0032))
        s.B = np.random.RandomState(9).rand(sum(len(x) for x in T0))**1.6*1.25+.10
        s.P, s.V, s.T0, s.LF, s.SZ = np.concatenate(P), np.concatenate(V), np.concatenate(T0), np.concatenate(LF), np.concatenate(SZ)
    def pos(s, a):
        k = 1.1; e = (1-np.exp(-k*a))/k; p = s.P+s.V*e[:, None]; z = p[:, 2]-4.9*a*a; fl = -.05; n = z < fl; z = np.where(n, fl+np.abs(np.sin((z-fl)*9))*.05*np.exp(-a), z); return np.stack([p[:, 0], p[:, 1], z], 1)
    def draw(s, t):
        """返回要加上去的光（线性）：细亮的头、渐隐的尾巴；离焦的只留淡淡一团"""
        o = np.zeros((H, W, 3), np.float32); i = min(max(int(round(t*24)), 0), len(s.M)-1); a = t-s.T0; ok = (a > .004) & (a < s.LF)
        if not ok.any(): return o
        Mi = np.linalg.inv(s.M[i]); ln, foc, fs, _ = s.L[i]; f = ln/36*W; K = 6; Q = []
        for d in np.linspace(.024, 0, K+1): c = s.pos(np.maximum(a-d, 0))@Mi[:3, :3].T+Mi[:3, 3]; z = np.maximum(-c[:, 2], .05); ok &= c[:, 2] < -.05; Q.append(np.stack([W/2+c[:, 0]/z*f, H/2-c[:, 1]/z*f], 1))
        z = np.maximum(z, .05); coc = np.minimum(np.abs(z-foc)/z*(ln/1000)**2/(fs*max(foc-ln/1000, .05))/.036*W, 26*W/1920); h = np.clip(a/s.LF, 0, 1); w = s.SZ*.62/z*f; I = 17.0*(1-h)**1.7*s.B; col = np.stack([.18-.16*h, .56-.40*h, np.ones_like(h)], 1).astype(np.float32); L1 = np.zeros((H, W, 3), np.float32); L2 = np.zeros((H//2, W//2, 3), np.float32)
        for k in np.where(ok)[0]:
            p = np.stack([q[k] for q in Q])
            if p[:, 0].max() < -40 or p[:, 0].min() > W+40 or p[:, 1].max() < -40 or p[:, 1].min() > H+40 or np.abs(p[0]-p[-1]).max() > W*.35: continue
            if coc[k] < 10*W/1920:
                e = I[k]*min(1.0, w[k])*min(1.0, (3.0*W/1920/max(coc[k], .01))**.7)
                for j in range(K): g = e*((j+1)/K)**2.2; cv2.line(L1, tuple(int(v) for v in p[j]*16), tuple(int(v) for v in p[j+1]*16), tuple(float(v) for v in col[k]*g), 2 if w[k] > 2.1 and j >= K-2 else 1, cv2.LINE_AA, 4)
            else:
                r = coc[k]/4; e = I[k]*min(1.0, w[k])*max(w[k], .7)/(4*r)*.16; t_ = tuple(float(v) for v in col[k]*e); q = p/2; cv2.line(L2, tuple(int(v) for v in q[K//2]*16), tuple(int(v) for v in q[-1]*16), t_, max(1, int(round(2*r))), cv2.LINE_AA, 4)
        L2 = cv2.GaussianBlur(L2, (0, 0), 3.4*W/1920); o = L1+cv2.resize(L2, (W, H), interpolation=cv2.INTER_LINEAR); return o+cv2.GaussianBlur(L1, (0, 0), 3.2*W/1920)*.8+cv2.GaussianBlur(L1, (0, 0), 20*W/1920)*1.3
SP_ = None
def flick(t):
    """头两拍：灯没开，只有焊花一闪一闪照亮"""
    r = np.random.RandomState(int(t*24)*3+5); a = 0
    for x0, x1, k in ((.12, .56, .34), (1.0, 1.32, .30)):
        if x0 <= t < x1: a = max(a, k*r.rand()**1.3)
    return a
def frame(n):
    """第 n 格（从 0 起）"""
    global SP_
    if n < DARK:
        t = (n-LINE0)/24; f = fit(seq("a", max(n-LINE0, 0), 496)); SP_ = SP_ or Sparks(); g = f**2.2
        if n < LINE0: g = g*flick(n/24)
        else: g = g*(.55+.45*ss(t, 0, .25)+.55*math.exp(-t/.10))
        g = g+SP_.draw(t); f = np.clip(g, 0, None); f = (f/(1+np.maximum(f-.7, 0)*.7))**(1/2.2)
        if n >= DARK-3: f = f*(DARK-n)/4
        return grade(np.clip(f, 0, 1), "dark", n)
    if n < GL0: return grade(np.zeros((H, W, 3), np.float32), "dark", n)
    if n < FO0: k = (n-GL0)/160; return grade(fit(seq("b", n-GL0, 160)), "dusk", n, ev=-.05-.20*ss(k, .5, 1), vig=.9, grain=.0085)
    if n < BLK:
        p = f"{S}/f/c2/follow_{FW}/{n-FO0:04d}"; p = next((q for q in (p+".png", p+".jpg") if os.path.exists(q)), None)
        if p is None: return np.zeros((H, W, 3), np.float32)
        return grade(fit(cv2.imread(p)), "dusk", n, grain=.0075)
    i = n-BLK; f = fit(seq("t", max(i-6, 0), 144)) if i >= 6 else np.zeros((H, W, 3), np.float32); return grade(f, "dark", n, vig=.4)
def work(a):
    lo, hi, out = a; cv2.setNumThreads(1); q = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgr24", "-s", f"{W}x{H}", "-r", "24", "-i", "-", "-c:v", "libx264", "-preset", "slow" if W >= 1900 else "veryfast", "-crf", "12" if W >= 1900 else "17", "-pix_fmt", "yuv420p", out], stdin=subprocess.PIPE)
    for n in range(lo, hi): q.stdin.write((np.clip(frame(n), 0, 1)*255+.5).astype(np.uint8).tobytes())
    q.stdin.close(); q.wait(); return out
if __name__ == "__main__":
    a, b = (int(float(x)*16) for x in sys.argv[1:3]) if len(sys.argv) > 2 else (0, END); out = sys.argv[3] if len(sys.argv) > 3 else f"{S}/out_{W}.mp4"; d = f"{S}/cut_{W}_{a}"; os.makedirs(d, exist_ok=True); st = 48; J = [(i, min(i+st, b), f"{d}/{i:05d}.mp4") for i in range(a, b, st)]
    with mp.get_context("spawn").Pool(int(os.environ.get("EP", "3"))) as P:
        for q in P.imap_unordered(work, J): print("好", os.path.basename(q), flush=True)
    open(f"{d}/l.txt", "w").write("".join(f"file '{os.path.basename(j[2])}'\n" for j in J)); au = ["-ss", str(a/24), "-t", str((b-a)/24), "-i", S+"/aud/mix.wav"] if os.path.exists(S+"/aud/mix.wav") else []; pad = f"pad={W}:{int(W*9/32)*2}:0:(oh-ih)/2:black"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", f"{d}/l.txt", *au, "-vf", pad, "-c:v", "libx264", "-preset", "slow" if W >= 1900 else "fast", "-crf", os.environ.get("CRF", "15" if W >= 1900 else "20"), "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "320k", "-movflags", "+faststart", "-shortest", out], check=True); print("成片", out, round(os.path.getsize(out)/1e6, 1), "MB")
