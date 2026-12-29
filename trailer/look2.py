"""成片调色：现成镜头大多是正午的蓝天黄沙，统一压成暗、低饱和、钢青 + 琥珀；再加光晕、暗角、颗粒"""
import numpy as np, cv2, os, subprocess
W = int(os.environ.get("EW", "1920")); H = int(round(W*804/1920/2))*2
def ss(x, a, b): t = np.clip((x-a)/(b-a), 0, 1); return t*t*(3-2*t)
_y, _x = np.mgrid[0:H, 0:W].astype(np.float32); _r = np.sqrt(((_x/W-0.5)*2)**2*0.80+((_y/H-0.5)*2)**2*0.55); VIG = (1-0.55*ss(_r, 0.45, 1.35))[..., None].astype(np.float32)
LW = np.array([0.2126, 0.7152, 0.0722], np.float32)
_g = [cv2.GaussianBlur(np.random.RandomState(i).randn(H+64, W+64).astype(np.float32), (0, 0), 0.75) for i in range(6)]; _g = [g/g.std() for g in _g]
D = dict(ev=0.0, con=1.0, sat=0.80, sky=0.45, skyv=0.66, warm=0.5, teal=0.5, hal=0.10, bloom=0.10, vig=1.0, grain=0.010, blk=0.0, pivot=0.18, tint=(1, 1, 1))
LOOK = dict(day=dict(ev=-0.55, con=1.32, sat=0.74), dusk=dict(ev=-0.25, con=1.22, sat=0.86, sky=0.8, skyv=0.9, warm=0.35), dark=dict(ev=0.0, con=1.05, sat=0.95, sky=1.0, skyv=1.0, warm=0.1, teal=0.2, vig=0.6), sight=dict(ev=-0.35, con=1.20, sat=0.62, sky=1.0, skyv=1.0, warm=0.0, teal=0.15, vig=0.0, hal=0.03, bloom=0.04), storm=dict(ev=-0.85, con=1.42, sat=0.62, sky=0.36, skyv=0.64, teal=0.7))
def grade(f, look="day", i=0, **k):
    """f：uint8 / float BGR 0～1"""
    p = dict(D, **LOOK[look], **k); x = (f.astype(np.float32)/255 if f.dtype == np.uint8 else f.astype(np.float32))[..., ::-1]
    if p["sky"] < 1 or p["skyv"] < 1:      # 蓝的那一片：去色、压暗
        mx = x.max(-1); mn = x.min(-1); c = mx-mn; b = np.clip((x[..., 2]-np.maximum(x[..., 0], x[..., 1]*0.92))/np.maximum(mx, 1e-3), 0, 1); m = cv2.GaussianBlur((ss(b, 0.02, 0.22)).astype(np.float32), (0, 0), 2.0)[..., None]; l = (x@LW)[..., None]; x = x*(1-m)+((l+(x-l)*p["sky"])*p["skyv"])*m
    x = np.maximum(x, 0)**2.2*2**p["ev"]*np.array(p["tint"], np.float32); s = cv2.resize(x, (W//4, H//4), interpolation=cv2.INTER_AREA); hi = np.maximum(s-0.55, 0); b1 = cv2.GaussianBlur(hi, (0, 0), 5); b2 = cv2.GaussianBlur(hi, (0, 0), 26); gl = cv2.resize(b1*np.array([1.0, .42, .16], np.float32)*p["hal"]*3+b2*np.array([1.0, .80, .58], np.float32)*p["bloom"]*3, (W, H), interpolation=cv2.INTER_LINEAR); x = x+gl
    l = (x@LW)[..., None]; pv = p["pivot"]; x = np.maximum(x, 1e-6); x = pv*(x/pv)**(1+(p["con"]-1)*0.85); x = x/(1+np.maximum(x-0.62, 0)*0.75); l = (x@LW)[..., None]; fire = cv2.GaussianBlur((ss(x[..., 0]-x[..., 2], 0.16, 0.42)*ss(x[..., 0], 0.30, 0.65)).astype(np.float32), (0, 0), 1.5)[..., None]; x = l+(x-l)*(p["sat"]+(1.12-p["sat"])*fire)
    q = np.clip(l, 0, 1)**0.45; sh = (1-ss(q, 0.0, 0.55)); hg = ss(q, 0.45, 1.0); x = x*(1+sh*p["teal"]*np.array([-0.16, 0.0, 0.17], np.float32)+hg*p["warm"]*np.array([0.09, 0.015, -0.13], np.float32)); v = 1-(1-VIG)*p["vig"]; x = np.clip(x*v, 0, 1)**(1/2.2)
    if p["blk"]: x = np.clip((x-p["blk"])/(1-p["blk"]), 0, 1)
    r = np.random.RandomState(i*7+1); g = _g[r.randint(6)]; a, b = r.randint(0, 64, 2); n = g[a:a+H, b:b+W]; l = (x@LW); x = x+(n*p["grain"]*(0.35+1.0*np.sqrt(np.clip(l*(1-l)*4, 0, 1))))[..., None]; return np.clip(x, 0, 1)[..., ::-1].astype(np.float32)
class Clip:
    """一段现成的镜头：按帧取，中间帧能插（放慢用）"""
    def __init__(s, p, crop=None): s.p = p; o = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height,nb_frames", "-of", "csv=p=0", p], capture_output=True, text=True).stdout.strip().split(","); s.w, s.h, s.n = int(o[0]), int(o[1]), int(o[2]); s.c = {}; s.a = None
    def load(s, a, b):
        a = max(0, a); b = min(s.n-1, b); q = subprocess.run(["ffmpeg", "-v", "error", "-i", s.p, "-vf", f"select='between(n,{a},{b})'"+(f",crop=1920:804" if s.h > 804 else ""), "-vsync", "0", "-f", "rawvideo", "-pix_fmt", "bgr24", "-"], capture_output=True).stdout; s.f = np.frombuffer(q, np.uint8).reshape(-1, 804, 1920, 3); s.a = a; s.f = s.f if W == 1920 else np.stack([cv2.resize(q_, (W, H), interpolation=cv2.INTER_AREA) for q_ in s.f]); return s
    def at(s, t):
        u = min(max(t-s.a, 0), len(s.f)-1); i = int(u); k = u-i
        if k < 0.02 or i+1 >= len(s.f): return s.f[i].astype(np.float32)/255
        if k > 0.98: return s.f[i+1].astype(np.float32)/255
        return warp(s.f[i], s.f[i+1], k)
_dis = cv2.DISOpticalFlow_create(cv2.DISOPTICAL_FLOW_PRESET_MEDIUM)
def warp(a, b, k):
    """按光流补中间帧"""
    ga, gb = cv2.cvtColor(a, cv2.COLOR_BGR2GRAY), cv2.cvtColor(b, cv2.COLOR_BGR2GRAY); f = _dis.calc(ga, gb, None); r = _dis.calc(gb, ga, None); X, Y = np.meshgrid(np.arange(a.shape[1], dtype=np.float32), np.arange(a.shape[0], dtype=np.float32)); p = cv2.remap(a, X-f[..., 0]*k, Y-f[..., 1]*k, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE).astype(np.float32); q = cv2.remap(b, X-r[..., 0]*(1-k), Y-r[..., 1]*(1-k), cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE).astype(np.float32); return (p*(1-k)+q*k)/255
