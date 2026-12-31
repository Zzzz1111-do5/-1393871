"""总装：一块钢料变成炮弹 → 合盖全黑 → 追着冲锋的 99A 到炮口 → 开火、跟飞、打中、殉爆、炮塔飞起来砸下来、全景 → 黑场。整条只有一镜，两处接头藏在黑场和炮口强光里。结尾是 SABOT 五个钢字从烧红冷成黑钢（title2.py）；TITLE=flat 换成纯黑底白色平面字。
EW=1920 python final.py [起拍 止拍 输出.mp4]      EW 可以小一点先看个大概"""
import os, sys, glob, math, subprocess, multiprocessing as mp, numpy as np, cv2
S = os.environ["S"]; sys.path.insert(0, S+"/code"); from pic import rexr, aces, tone, hall, hy, film; from look2 import grade, warp, W, H; import look2
BT = 2/3; B16 = 16; LINE0, DARK, GL0, FO0, BLK, END = 2*16, 776, 49*16, 59*16, 93*16, 102*16; NA = 47*16; NF = 34*16; FLAT = os.environ.get("TITLE") == "flat"; END = 100*16 if FLAT else END; FW = os.environ.get("FW", "1536"); SFX = os.environ.get("SFX", "")      # SFX=_p：用粗样那批小图
def ss(x, a=0., b=1.): t = min(max((x-a)/(b-a), 0), 1); return t*t*(3-2*t)
def fit(f):
    """放大到成片尺寸，补一点锐度；出来都是 0～1"""
    f = f.astype(np.float32)/255 if f.dtype == np.uint8 else f.astype(np.float32)
    if f.shape[1] == W: return f
    if f.shape[1] > W: return cv2.resize(f, (W, H), interpolation=cv2.INTER_AREA)
    g = cv2.resize(f, (W, H), interpolation=cv2.INTER_LANCZOS4); return np.clip(g+(g-cv2.GaussianBlur(g, (0, 0), 1.1))*.42, 0, 1)
WOK = os.path.exists(S+"/take/w.ok") and not SFX      # 装箱那段换了真木料重渲的一批（take/w，从 494 格起），齐了才用
def tp(kind, i): return f"{S}/take/w/{i:04d}.exr" if WOK and kind == "a" and i >= 494 else f"{S}/take/{kind}{SFX}/{i:04d}.exr"
def aa(f):
    """战场那两段轮廓上的锯齿：找出边的走向，顺着边抹一两个像素，横着不动，细节不糊"""
    f = f.astype(np.float32)/255 if f.dtype == np.uint8 else f; k = f.shape[1]/1536; L = f@np.array([.114, .587, .299], np.float32); gx, gy = cv2.Sobel(L, cv2.CV_32F, 1, 0)/4, cv2.Sobel(L, cv2.CV_32F, 0, 1)/4; b = lambda x: cv2.GaussianBlur(x, (0, 0), 1.7*k); xx, yy, xy = b(gx*gx), b(gy*gy), b(gx*gy); s = xx+yy; d = np.sqrt((xx-yy)**2+4*xy*xy); u = lambda x, a, c: (lambda q: q*q*(3-2*q))(np.clip((x-a)/(c-a), 0, 1)); w = u(np.sqrt(s), .025, .075)*u(d/(s+1e-6), .35, .75); th = .5*np.arctan2(2*xy, xx-yy)+np.pi/2; X, Y = np.meshgrid(np.arange(L.shape[1], dtype=np.float32), np.arange(L.shape[0], dtype=np.float32)); cx, cy = np.cos(th).astype(np.float32)*k, np.sin(th).astype(np.float32)*k; o = f*.28
    for r, g in ((1.1, .22), (2.3, .14)): o += g*(cv2.remap(f, X+cx*r, Y+cy*r, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)+cv2.remap(f, X-cx*r, Y-cy*r, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE))
    return f+(o-f)*w[..., None].astype(np.float32)
_c = {}
def get(kind, i):
    k = (kind, i)
    if k not in _c:
        if len(_c) > 12: _c.clear()
        p = tp(kind, i)
        if not os.path.exists(p): return None
        E = rexr(p); C = E["C"]
        if kind == "b": q = tone(C)
        elif kind == "a": q = film(hall(C, next(v for n_, v in E.items() if "Mist" in n_).squeeze(), hy(i/24)))**(1/2.2)
        else: q = film(C)**(1/2.2)
        _c[k] = (np.clip(q, 0, 1)[..., ::-1]*255+.5).astype(np.uint8)
    return _c[k]
def calm(kind, i, f):
    """木丝、木纹太细，一格一格的噪点会闪：前后两格按光流挪过来一起平均，对不上的地方不掺"""
    o = f.astype(np.float32); s = np.ones(o.shape[:2], np.float32); g0 = cv2.cvtColor(f, cv2.COLOR_BGR2GRAY); X, Y = np.meshgrid(np.arange(o.shape[1], dtype=np.float32), np.arange(o.shape[0], dtype=np.float32)); o0 = o.copy()
    for j in (i-1, i+1):
        g = get(kind, j) if os.path.exists(tp(kind, j)) else None
        if g is None: continue
        fl = look2._dis.calc(g0, cv2.cvtColor(g, cv2.COLOR_BGR2GRAY), None); q = cv2.remap(g, X+fl[..., 0], Y+fl[..., 1], cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE).astype(np.float32); d = cv2.GaussianBlur(np.abs(q-o0).max(2), (0, 0), 1.6); k = .8*np.exp(-(d/13)**2); o += q*k[..., None]; s += k
    return o/s[..., None]/255
def seq(kind, i, n):
    """没渲的那几格用前后两格按光流补"""
    i = min(max(i, 0), n-1); f = get(kind, i)
    if f is not None: return calm(kind, i, f) if WOK and kind == "a" and i >= 495 else f.astype(np.float32)/255
    a = next((j for j in range(i, -1, -1) if os.path.exists(tp(kind, j))), None); b = next((j for j in range(i, n) if os.path.exists(tp(kind, j))), None)
    if a is None or b is None: j = a if b is None else b; return get(kind, j).astype(np.float32)/255 if j is not None else np.zeros((H, W, 3), np.float32)
    return warp(get(kind, a), get(kind, b), (i-a)/(b-a))
# ---------------------------------------------------------------- 流水线里飞溅的火花：按那段真实机位算透视、虚实、拖影
_P = .95; _B = 2/3
class Sparks:
    """焊机、砂轮甩出来的火花：重力、落地弹一下；离焦的变成一颗颗光斑"""
    # 从几秒到几秒, 在哪儿, 朝哪儿, 多少粒, 初速, 散多开, 重力（负的是往上飘的火星）, 活多久
    SRC = [(-1.0, 3.0, (x, -1.15, z), (.18, 1.0, .42), 260, 2.6, .50, 9.8, 1.0) for x in (0.0, -.95, -1.9) for z in (.10, .55)]+[(-.8, 3.4, (x, y, .30), (.15, .25, 1.0), 110, .42, .75, -.30, 2.4) for x in (.05, -.9) for y in (-.7, .3)]
    SRC += [(b*_B-.004, b*_B+.030, (.07*math.cos(a), _P+.07*math.sin(a), .035), (math.cos(a), math.sin(a), .38), 330, 4.6, .42, 9.8, .75) for b in (5, 6, 7) for a in np.linspace(0, 6.283, 7)[:-1]]+[(b*_B, b*_B+.25, (.0, _P, .30), (.2, .1, 1.0), 200, .9, 1.2, -.2, 1.6) for b in (5, 6, 7)]
    SRC += [(b*_B, b*_B+.18, (.012, 3*_P+.0740, .008+.5*ss((b+.12-12.4)/5, .05, .95)), (.75, .55, .22), 30, 1.5, .55, 9.8, .42) for b in np.arange(12.7, 17.0, .25)]+[(20.5*_B-.004, 20.5*_B+.03, (.075*math.cos(a), 4*_P+.075*math.sin(a), .056), (math.cos(a), math.sin(a), .25), 22, 1.6, .35, 9.8, .35) for a in np.linspace(0, 6.283, 7)[:-1]]
    def __init__(s):
        z = np.load(S+"/tex/linecam.npz"); s.M, s.L = z["M"], z["L"]; r = np.random.RandomState(6); P, V, T0, LF, SZ = [], [], [], [], []
        G = []
        for a, b, p, d, n, v, sp, gr, lf in s.SRC: G.append(np.full(n, gr)); d = np.array(d, float); d /= np.linalg.norm(d); q = d+r.randn(n, 3)*sp; q /= np.linalg.norm(q, axis=1)[:, None]; P.append(np.array(p)+r.randn(n, 3)*(.012 if gr > 0 else .16)); V.append(q*(v*r.uniform(.15, 1.35, n))[:, None]); T0.append(a+(b-a)*r.rand(n)**1.0); LF.append(r.uniform(.25, 1.15, n)*lf); SZ.append(np.clip(r.lognormal(math.log(.0011), .45, n), .0005, .0032))
        s.G = np.concatenate(G); s.B = np.random.RandomState(9).rand(sum(len(x) for x in T0))**1.6*1.25+.10
        s.P, s.V, s.T0, s.LF, s.SZ = np.concatenate(P), np.concatenate(V), np.concatenate(T0), np.concatenate(LF), np.concatenate(SZ)
    def pos(s, a):
        k = 1.1; e = (1-np.exp(-k*a))/k; p = s.P+s.V*e[:, None]; z = p[:, 2]-s.G*.5*a*a; p = p+np.where(s.G < 0, .05, 0)[:, None]*np.stack([np.sin(a*3.1+s.T0*9), np.cos(a*2.3+s.T0*7), a*0], 1); fl = np.where(np.abs(p[:, 0]) > .30, -.90, -.03); n = (z < fl) & (s.G > 0); z = np.where(n, fl+np.abs(np.sin((z-fl)*9))*.05*np.exp(-a), z); return np.stack([p[:, 0], p[:, 1], z], 1)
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
def app(i, nm="appr", n=160):
    """开火前追车那段：缺的格用前后两张按光流补（只有粗样会缺）"""
    P = lambda j: next((q for q in (f"{S}/f/c2/{nm}_{FW}/{j:04d}.png", f"{S}/f/c2/{nm}_{FW}/{j:04d}.jpg") if os.path.exists(q)), None)
    if P(i): return cv2.imread(P(i))
    a = next((j for j in range(i, -1, -1) if P(j)), None); b = next((j for j in range(i, n) if P(j)), None)
    if a is None or b is None: j = a if b is None else b; return None if j is None else cv2.imread(P(j))
    return (np.clip(warp(cv2.imread(P(a)), cv2.imread(P(b)), (i-a)/(b-a)), 0, 1)*255).astype(np.uint8)
_f = {}
def folp(i): p = f"{S}/f/c2/follow_{FW}/{i:04d}"; return next((q for q in (p+".png", p+".jpg") if os.path.exists(q)), None)
def fol(i):
    """跟拍那段：缺的帧用前后两张按光流补（只有粗样会缺）"""
    if folp(i): return cv2.imread(folp(i))
    a = next((j for j in range(i, -1, -1) if folp(j)), None); b = next((j for j in range(i, NF) if folp(j)), None)
    if SFX and 0 < i < 166 and a is not None and b is not None: return cv2.imread(folp(a if i-a <= b-i else b))      # 粗样里飞得快的地方不硬补，免得出重影
    if a is None or b is None: j = a if b is None else b; return None if j is None else cv2.imread(folp(j))
    return (np.clip(warp(cv2.imread(folp(a)), cv2.imread(folp(b)), (i-a)/(b-a)), 0, 1)*255).astype(np.uint8)
def embers(t):
    """片名边上飘起来的火星：细，慢，忽明忽暗，越飘越红，三秒里慢慢灭掉"""
    r = np.random.RandomState(12); n = 70; t0 = .25+1.9*r.rand(n)**1.3; lf = 1.0+2.0*r.rand(n); x0 = .24+.54*r.rand(n); y0 = .60-.22*r.rand(n); vx = r.randn(n)*.012+.010; vy = .055+.10*r.rand(n); ph = r.rand(n)*6.28; sz = np.clip(r.lognormal(0, .45, n), .5, 2.4)*W/1920; o = np.zeros((H, W, 3), np.float32); a = t-t0; ok = (a > 0) & (a < lf)
    for k in np.where(ok)[0]:
        h = a[k]/lf[k]; e = (1-h)**1.5*min(a[k]*8, 1)*(.7+.3*math.sin(t*23+ph[k]))*1.5; P = []
        for u in (a[k]-.02, a[k]+.02): P.append(((x0[k]+vx[k]*u+.012*math.sin(u*2.6+ph[k]))*W, (y0[k]-vy[k]*u*(1-.12*u))*H))
        cv2.line(o, tuple(int(v*16) for v in P[0]), tuple(int(v*16) for v in P[1]), (float(.06*e*(1-h)), float(.38*e*(1-.6*h)), float(1.0*e)), max(1, int(round(sz[k]))), cv2.LINE_AA, 4)
    return o+cv2.GaussianBlur(o, (0, 0), 5*W/1920)*1.4 if ok.any() else o
_w = {}
def word(s="SABOT", cap=.150, track=.34):
    """片名：白字，平的。cap 字高占画面高的几成，track 字距占字高的几成；四倍大小画好再缩，边缘干净"""
    if "w" not in _w:
        from PIL import Image, ImageDraw, ImageFont; q = 4; fp = S+"/f/assets/font/barlowcond700.ttf"; F0 = ImageFont.truetype(fp, 1000); h0 = F0.getbbox("T")[3]-F0.getbbox("T")[1]; ft = ImageFont.truetype(fp, int(round(1000*cap*H*q/h0))); B = [ft.getbbox(c) for c in s]; hc = ft.getbbox("T"); gp = track*cap*H*q; tw = sum(b[2]-b[0] for b in B)+gp*(len(s)-1); im = Image.new("L", (W*q, H*q), 0); d = ImageDraw.Draw(im); x = (W*q-tw)/2; y = (H*q-(hc[3]-hc[1]))/2-hc[1]
        for c, b in zip(s, B): d.text((x-b[0], y), c, font=ft, fill=255); x += b[2]-b[0]+gp
        a = cv2.resize(np.asarray(im), (W, H), interpolation=cv2.INTER_AREA).astype(np.float32)/255; _w["w"] = np.repeat(a[..., None], 3, 2)
    return _w["w"]
SP_ = None; _e0 = {}; WAR = dict(grain=.0070, con=1.43, ev=-.12, sat=.92)      # 战场那两段的调子：黑的沉下去，火亮出来
def flick(t):
    """头两拍：黑里头炉口的火光一点点亮起来，带着火苗的跳动"""
    return ss(t, .18, 1.30)**2.6*(.80+.20*math.sin(t*31)*math.sin(t*17.3+1))
def frame(n):
    """第 n 格（从 0 起）"""
    global SP_
    if n < DARK:
        t = (n-LINE0)/24; f = fit(seq("a", max(n-LINE0, 0), NA)); SP_ = SP_ or Sparks(); g = f**2.2
        if n < LINE0: E0 = _e0 or _e0.update(rexr(next(p for p in (f"{S}/take/a{SFX}/0000.exr",)))) or _e0; C = hall(E0["C"], next(v for k_, v in E0.items() if "Mist" in k_).squeeze(), hy(0))*flick(n/24); g = fit(np.clip(film(C)**(1/2.2), 0, 1)[..., ::-1].astype(np.float32))**2.2
        else: g = g*(1+.35*math.exp(-t/.12))
        g = g+SP_.draw(t); f = np.clip(g, 0, None); f = (f/(1+np.maximum(f-.7, 0)*.7))**(1/2.2)
        if n >= DARK-3: f = f*(DARK-n)/4
        return grade(np.clip(f, 0, 1), "dark", n, grain=.0065, con=1.10)
    if n < GL0: return grade(np.zeros((H, W, 3), np.float32), "dark", n)
    if n < FO0:      # 全黑里天光一点点透进来：先亮的是天和沙尘，再是车
        i = n-GL0; g = app(i); g = np.zeros((H, W, 3), np.float32) if g is None else fit(aa(g)); x = ss(i, 3, 40); g = np.clip(g**2.2*(x**2.0)*(1+.9*math.exp(-((i-34)/11)**2)), 0, 4); g = (g/(1+np.maximum(g-.75, 0)*.8))**(1/2.2); return grade(np.clip(g, 0, 1), "dusk", n, **WAR)
    if n < BLK:
        g = fol(n-FO0); return grade(fit(aa(g)), "dusk", n, **WAR) if g is not None else np.zeros((H, W, 3), np.float32)
    if FLAT: b = (n-BLK)/16; k = ss(b, 1.0, 1.19)*(1-ss(b, 5.6, 6.1)); return word()*k      # 黑一拍，字切出来，停五拍，收掉
    i = n-BLK; f = fit(seq("t", i, 144)); g = f**2.2+embers(i/24); return grade(np.clip(g/(1+np.maximum(g-.7, 0)*.7), 0, 1)**(1/2.2), "dark", n, vig=.4, grain=.0065, con=1.08)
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
