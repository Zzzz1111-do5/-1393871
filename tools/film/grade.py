"""最后一道调色：每一镜按自己的明暗分布把暗部压下去、亮部提起来（合成出来的画面留了余量，直接看偏灰），颜色跟着加一点但不冲；
先把合成时加的颗粒压掉一半以上，调完再补一层均匀的，不然颗粒会跟着对比一起放大。
FILM=… python grade.py out.jpg k01:60 s13:60 …   左原样右调过，对照看
FILM=… python grade.py clips k01 s13 …       把这几镜整个调好，存到 gclip/"""
import os, sys, json, numpy as np, cv2, numba as nb
F = os.environ.get("FILM", ""); TAB = os.path.join(os.path.dirname(os.path.abspath(__file__)), "grade.json")
# 每镜单独改：k 走几成，lo / hi 暗部和亮部压到哪儿，c 颜色
FIX = {"m1": dict(k=0.35), "m2": dict(k=0.35), "p01": dict(k=0.55, lo=0.07, hi=0.95), "s13": dict(k=0.55), "s36": dict(k=0.5), "s12": dict(k=0.75, lo=0.10, hi=0.78, c=0.72), "s17": dict(k=0.75, lo=0.10, hi=0.80, c=0.72)}
def curve(p1, p99, k=0.66, lo=0.085, hi=0.90, top=1.95):
    """亮度曲线（1024 格）和中段斜率"""
    a = p1+(lo-p1)*k if p1 > lo else p1; b = p99+(hi-p99)*k if p99 < hi else p99; s = (b-a)/(p99-p1)
    if s > top: m = 0.5*(a+b); a, b = m-(p99-p1)*top/2, m+(p99-p1)*top/2; s = top
    x = np.arange(1024)/1023.0; y = a+(x-p1)*s; t = 0.10; y = np.where(y < t, t*np.exp((y-t)/t), y); q = 0.86; y = np.where(y > q, 1-(1-q)*np.exp(-(y-q)/(1-q)), y); return y.astype(np.float32), float(s)
@nb.njit(cache=True, fastmath=True, parallel=True)
def _go(x, b, L, cg, sn, g, o):
    h, w = x.shape[:2]
    for y in nb.prange(h):
        for i in range(w):
            r = np.zeros(3, np.float32)
            for c in range(3):
                d = float(x[y, i, c])-b[y, i, c]; a = abs(d)/sn; k = (a-1.0)*0.5; k = 0.0 if k < 0 else (1.0 if k > 1 else k); k = k*k*(3-2*k); r[c] = b[y, i, c]+d*(0.45+0.55*k)
            Y = 0.0722*r[0]+0.7152*r[1]+0.2126*r[2]; q = Y*1023.0; q = 0.0 if q < 0 else (1022.99 if q > 1022.99 else q); j = int(q); f = q-j; Z = L[j]*(1-f)+L[j+1]*f; n = g[y, i]*(0.35+1.3*min(Z, 1-Z))
            for c in range(3):
                v = (Z+(r[c]-Y)*cg+n)*255.0+0.5; o[y, i, c] = 0 if v < 0 else (255 if v > 255 else int(v))
def degrain(x, i, amt):
    """合成时加的颗粒是按帧号生成的，照样生成一遍减掉（x：0～1 的 BGR）；系数是压片以后还剩下的成数"""
    h, w = x.shape[:2]; r = np.random.RandomState(i); a = cv2.GaussianBlur(r.randn(h, w).astype(np.float32), (0, 0), 0.55)[..., None]*1.6*0.94; b = 0.3*r.randn(h, w, 3).astype(np.float32)[..., ::-1]*np.array([0.14, 0.53, 0.29], np.float32)
    l = cv2.GaussianBlur(x, (0, 0), 2)@np.array([0.11, 0.59, 0.3], np.float32); return (x-(a+b)*amt*(0.35+1.1*np.sqrt(np.clip(l*(1-l)*4, 0, 1)))[..., None]).astype(np.float32)
def table():
    try: return json.load(open(TAB))
    except Exception: return {}
def measure(k, clip, n=9):
    """量一镜的暗部和亮部（瞄准镜只算镜子里面）"""
    c = cv2.VideoCapture(clip); m = int(c.get(7)); v = []; i = 0; want = set(np.linspace(0, m-1, n).astype(int).tolist())
    while True:
        ok, x = c.read()
        if not ok: break
        if i in want: y = cv2.resize(x, None, fx=0.25, fy=0.25, interpolation=cv2.INTER_AREA)@np.array([0.0722, 0.7152, 0.2126])/255; y = y[y > 0.05] if x.shape[0] > 1000 else y; v.append(np.percentile(y, [1, 99]))
        i += 1
    return [round(float(q), 3) for q in np.median(v, 0)]
_nz = {}
class Grade:
    def __init__(s, k, clip=None, sight=False):
        t = table(); p = t.get(k) or (measure(k, clip) if clip else None); s.on = p is not None
        if not s.on: return
        if k not in t and clip: t = table(); t[k] = p; json.dump(t, open(TAB, "w"), indent=0, sort_keys=True)
        # 瞄准镜：亮部不能提，不然绿色的分划看不清
        f = dict(FIX.get(k) or (dict(k=0.8, hi=0.66, lo=0.07) if sight else {})); c = f.pop("c", 1.0); s.k = k; s.L, sl = curve(*p, **f); s.c = c*sl**0.55; s.sl = sl
    def __call__(s, x, i):
        if not s.on: return x
        h, w = x.shape[:2]
        if (h, w) not in _nz: r = np.random.RandomState(7); _nz[(h, w)] = [cv2.GaussianBlur(r.randn(h, w).astype(np.float32), (0, 0), 0.62)*1.75*0.0048 for _ in range(6)]
        g = _nz[(h, w)][i % 6]; g = np.roll(g, ((i*137) % h, (i*311) % w), (0, 1)); y = x.astype(np.float32)/255
        if s.k[0] != "m": y = degrain(y, i, 0.010 if h > 1000 else 0.0075)      # 态势图没加过颗粒
        o = np.empty_like(x); _go(y, cv2.GaussianBlur(y, (0, 0), 1.1), s.L, float(s.c), 1.7/255, g, o); return o
def src(k): p = f"{F}/clip/{k}.mp4"; return p if os.path.exists(p) else f"{F}/clip_old/{k}.mp4"
def whole(k):
    """整镜调好存一份近无损的（gclip/），剪辑直接用"""
    import subprocess; p = src(k); q = f"{F}/gclip/{k}.mp4"; os.makedirs(f"{F}/gclip", exist_ok=True)
    if os.path.exists(q) and os.path.getmtime(q) > max(os.path.getmtime(p), os.path.getmtime(__file__)): return False
    c = cv2.VideoCapture(p); w, h, n = int(c.get(3)), int(c.get(4)), int(c.get(7)); G = Grade(k, p, h > 1000)
    e = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgr24", "-s", f"{w}x{h}", "-r", "24", "-i", "-", "-c:v", "libx264", "-preset", "fast", "-crf", "8", "-pix_fmt", "yuv444p", "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", q+".tmp.mp4"], stdin=subprocess.PIPE)
    for i in range(n):
        ok, x = c.read()
        if not ok: break
        e.stdin.write(G(x, i).tobytes())
    e.stdin.close(); e.wait(); os.replace(q+".tmp.mp4", q); print(k, n, "帧", table().get(k), "斜率", round(G.sl, 2), flush=True); return True
if __name__ == "__main__":
    if sys.argv[1] == "clips": nb.set_num_threads(2); cv2.setNumThreads(2); [whole(k) for k in sys.argv[2:]]; sys.exit()
    o = []
    for a in sys.argv[2:]:
        k, i = a.split(":"); p = src(k); c = cv2.VideoCapture(p); c.set(1, int(i)); ok, x = c.read(); G = Grade(k, p, x.shape[0] > 1000); y = G(x, int(i)); h = int(x.shape[0]*900/x.shape[1]); print(k, table().get(k), "斜率", round(G.sl, 2)); o.append(np.hstack([cv2.resize(q, (900, h), interpolation=cv2.INTER_AREA) for q in (x, y)]))
    cv2.imwrite(sys.argv[1], np.vstack(o), [1, 90])
