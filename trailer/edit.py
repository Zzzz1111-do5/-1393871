"""剪辑：按拍子（90 拍 / 分，一拍 16 帧）把镜头排好、调色、加抖动和闪光，出画面。
EW=960 python edit.py draft [从第几拍 到第几拍]   小样；  EW=1920 python edit.py full"""
import sys, os, math, glob, json, subprocess, multiprocessing as mp, numpy as np, cv2
from look2 import *; S_ = os.environ["S"]; A = os.environ["W"] if False else "/tmp/claude-0/s/386342716769/scratchpad/wt/new"; B16 = 16
a = lambda n: f"{A}/film/shots/{n}.mp4"; b = lambda n: f"{A}/film2/shots/{n}.mp4"
# 起拍, 几拍, 镜头, 从第几帧, 速度, 调子, 其它（kick 开头一震，flash 开头一闪，z 推近，drop 压黑）
E = [
 (0, 2, None, 0, 1, "dark", {}),
 (2, 3, "mac:t90", 0, 1, "dark", {}), (5, 3, "mac:arat", 0, 1, "dark", {}), (8, 3, "mac:leo", 0, 1, "dark", {}), (11, 3, "mac:n99", 0, 1, "dark", {}),
 (14, 2, a("s02a"), 2, 1, "storm", {}), (16, 2, a("s06a"), 6, 1, "storm", {}), (18, 2, None, 0, 1, "dark", {}),
 # 集结
 (20, 4, a("s01"), 14, 1, "dusk", dict(z=(1.0, 1.05))), (24, 3, a("s03"), 24, 1, "dusk", {}), (27, 3, b("s30"), 30, 1, "dusk", {}), (30, 2, b("s05"), 34, 1, "day", {}), (32, 2, a("s02c"), 3, 1, "storm", {}), (34, 4, b("s21"), 4, 1, "day", {}), (38, 2, b("h01"), 54, 1, "storm", {}), (40, 2, a("s09"), 44, 1, "dusk", {}), (42, 2, b("h03"), 16, 1, "storm", {}), (44, 2, b("s02"), 52, 1, "day", {}), (46, 2, b("s27"), 52, 1, "day", {}), (48, 4, b("s19"), 22, 1, "dusk", dict(z=(1.0, 1.06))),
 # 伏击
 (52, 5, b("s07"), 40, 1, "sight", {}), (57, 1.5, b("s08"), 28, 1, "storm", dict(kick=1.0)), (58.5, 1.5, a("s06b"), 18, 1, "dusk", dict(kick=.6)), (60, 2, b("s09"), 32, 1, "sight", {}), (62, 2, b("p01"), 20, 1, "dusk", dict(kick=.5)), (64, 3, b("s11"), 44, 1, "day", {}), (67, 2, b("s17"), 40, 1, "sight", {}), (69, 1.5, b("h04"), 24, 1, "day", dict(kick=.8)), (70.5, 1.5, b("s18"), 4, 1, "day", dict(kick=.8)), (72, 4, b("s29"), 20, .9, "storm", dict(kick=1.0, z=(1.35, 1.45))),
 # 全面开战：一拍一刀
 (76, 1, b("s21"), 16, 1, "day", dict(kick=.5)), (77, 1, b("h05"), 33, 1, "storm", dict(kick=.6)), (78, 1, b("s26"), 30, 1, "storm", dict(kick=.4)), (79, 1, a("s11"), 46, 1, "storm", dict(kick=.4)), (80, 1, b("w01"), 40, 1, "storm", dict(kick=.6)), (81, 1, b("s31"), 24, 1, "dusk", {}), (82, 1, b("s16"), 12, 1, "day", dict(kick=.6)), (83, 1, a("s10b"), 36, 1, "storm", {}), (84, 1, b("h03"), 70, 1, "storm", dict(kick=.4)), (85, 1, b("s32"), 18, 1, "storm", dict(kick=.5)), (86, 1, b("s27"), 70, 1, "day", {}), (87, 1, a("s10c"), 12, 1, "storm", dict(kick=.8)), (88, 1, b("s13"), 110, 1, "day", {}), (89, 1, b("s22"), 40, 1, "day", dict(kick=.4)), (90, 1, b("n03"), 72, 1, "storm", dict(kick=.4)), (91, 1, b("h06"), 24, 1, "storm", {})]
Q = [(a("s02a"), 20, "storm"), (b("p01"), 26, "dusk"), (a("s06d"), 10, "storm"), (b("h05"), 52, "storm"), (b("s05"), 62, "day"), (a("s06b"), 22, "dusk"), (b("s14"), 50, "storm"), (b("s18"), 7, "day"), (a("s09"), 52, "dusk"), (b("s29"), 24, "storm"), (b("h04"), 28, "day"), (b("s30"), 66, "dusk"), (a("s07b"), 34, "storm"), (b("s12"), 62, "sight"), (b("s21"), 26, "day"), (b("s23"), 32, "storm")]
E += [(92+i*0.5, 0.5, p, n, 1, k, dict(kick=.35)) for i, (p, n, k) in enumerate(Q)]
F4 = [(b("s16"), 14, "day"), (a("s10c"), 20, "storm"), (b("s26"), 40, "storm"), (a("s06d"), 14, "storm"), (b("w01"), 52, "storm"), (b("s08"), 31, "storm"), (b("h05"), 38, "storm"), (b("s32"), 30, "storm"), (a("s11"), 60, "storm"), (b("p01"), 30, "dusk"), (b("n03"), 84, "storm"), (b("s18"), 20, "day"), (b("h04"), 32, "day"), (b("s14"), 70, "storm"), (b("s29"), 30, "storm"), (a("s06b"), 24, "dusk")]
E += [(100+i*0.25, 0.25, p, n, 1, k, dict(flash=.25 if i % 4 == 0 else 0)) for i, (p, n, k) in enumerate(F4)]
E += [(104, 4, a("s12"), 40, 1, "dusk", dict(kick=.8, z=(1.0, 1.07))), (108, 12, "title", 0, 1, "dark", {}), (120, 4.5, "mac:n99", 0, 1, "dark", dict(slow=1)), (124.5, 1.5, None, 0, 1, "dark", {})]
def wob(t, s): r = np.random.RandomState(s); return sum(0.6**i*math.sin(2*math.pi*(1+1.37*i)*t*(0.8+0.4*r.rand())+r.rand()*6.283) for i in range(4))/2
def move(f, z=1.0, dx=0, dy=0, ro=0.0):
    if abs(z-1) < 1e-4 and abs(dx)+abs(dy) < .05 and abs(ro) < 1e-4: return f
    M = cv2.getRotationMatrix2D((W/2, H/2), ro, z); M[0, 2] += dx; M[1, 2] += dy; return cv2.warpAffine(f, M, (W, H), flags=cv2.INTER_CUBIC, borderMode=cv2.BORDER_REFLECT)
class Mac:
    """暗场特写：灯位一张一张混过去；镜头按深度错一点位，加浮尘"""
    def __init__(s, n):
        from look import rexr; d = f"{S_}/mac/{n}"; g = lambda p: rexr(p); L = sorted(glob.glob(d+"/L??.exr")); q = g(d+"/K.exr"); s.ok = len(L) > 0; z = next((v for k, v in q.items() if "Depth" in k), None); sz = lambda x: cv2.resize(x, (W, H), interpolation=cv2.INTER_CUBIC); s.K = np.maximum(sz(q["C"]), 0); s.L = [np.maximum(sz(g(p)["C"]), 0) for p in L]; z = np.clip(z if z is not None else np.ones(q["C"].shape[:2]), 0.05, 60); s.z = cv2.GaussianBlur(cv2.resize(z.astype(np.float32), (W, H)), (0, 0), 3*W/1920); s.zf = float(np.percentile(s.z, 20)); r = np.random.RandomState(len(n)); s.m = np.stack([r.rand(90), r.rand(90), r.uniform(.5, 1.6, 90), r.uniform(-.02, .02, 90), r.uniform(-.015, .010, 90), r.gamma(1.5, 1.0, 90)], 1); s.X, s.Y = np.meshgrid(np.arange(W, dtype=np.float32), np.arange(H, dtype=np.float32))
    def at(s, t, d):
        """t 秒，d 总长"""
        from look import aces; k = t/d; e = k*k*(3-2*k)*0.55+k*0.45; u = e*(len(s.L)-1); x = s.K*0.9*min(1.0, k*5)
        for i, l in enumerate(s.L):
            w = max(0.0, 1-abs(u-i)/1.25)
            if w > 0: x = x+l*w*0.80
        x = x*min(1.0, k*9)*min(1.0, (1-k)*9+0.25); q = (s.zf/s.z-0.6); a = (e-0.5)*26*W/1920; x = cv2.remap(x, s.X+q*a, s.Y+q*a*0.12, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE); o = np.zeros((H//2, W//2), np.float32); lx = 0.5+(k-0.5)*0.9
        for mx, my, sz, vx, vy, br in s.m: px = ((mx+vx*t*2) % 1)*W/2; py = ((my+vy*t*2) % 1)*H/2; g = math.exp(-((px/(W/2)-lx)/0.33)**2); cv2.circle(o, (int(px*8), int(py*8)), int(max(1.0, sz*3.2*W/1920)*8), float(0.020*br*g/sz**1.4), -1, cv2.LINE_AA, 3)
        x = x+cv2.resize(cv2.GaussianBlur(o, (0, 0), 0.8), (W, H))[..., None]*np.array([1.0, .70, .42], np.float32); return aces(x)[..., ::-1]**(1/2.2)
def title(t, d):
    from PIL import Image, ImageDraw, ImageFont; k = min(1.0, t/0.10); f = ImageFont.truetype(f"{A}/film/kit/font/sans900.ttf", int(150*W/1920)); im = Image.new("L", (W, H), 0); dr = ImageDraw.Draw(im); s = "全面大战场"; sp = int(30*W/1920); ws = [dr.textlength(c, font=f) for c in s]; x = (W-sum(ws)-sp*4)/2; y = H*0.36
    for c, w in zip(s, ws): dr.text((x, y), c, font=f, fill=255); x += w+sp
    m = np.asarray(im, np.float32)/255; z = 1.0+0.035*t/d; m = move(m, z); u = _x/W if False else np.linspace(0, 1, W, dtype=np.float32)[None]; g = 0.55+0.45*np.exp(-((u-(0.05+0.95*t/d))/0.16)**2)*1.6; o = np.zeros((H, W, 3), np.float32); o += (m*g*0.74*k)[..., None]*np.array([.86, .93, 1.0], np.float32); o += cv2.GaussianBlur(m, (0, 0), 22*W/1920)[..., None]*np.array([.10, .26, .62], np.float32)*0.55*math.exp(-t/1.1); return np.clip(o*min(1.0, (d-t)/0.9), 0, 1)
def seg(j):
    i, w = j; cv2.setNumThreads(1); t0, n, p, f0, sp, lk, o = E[i]; a0 = int(round(t0*B16)); N = int(round((t0+n)*B16))-a0; d = N/24; out = f"{w}/{i:03d}.mp4"; sz = f"{W}x{H}"; q = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgr24", "-s", sz, "-r", "24", "-i", "-", "-c:v", "libx264", "-preset", "veryfast" if W < 1900 else "slow", "-crf", "16" if W < 1900 else "10", "-pix_fmt", "yuv420p", out], stdin=subprocess.PIPE); src = None
    if p and p.startswith("mac:"): src = Mac(p[4:]) if glob.glob(f"{S_}/mac/{p[4:]}/L??.exr") and os.path.exists(f"{S_}/mac/{p[4:]}/K.exr") else None
    elif p and p != "title": src = Clip(p).load(int(f0), int(f0+N*sp+2))
    for k in range(N):
        t = k/24
        if p == "title": f = title(t, d)
        elif src is None: f = np.zeros((H, W, 3), np.float32)
        elif isinstance(src, Mac): f = src.at(t, d)
        else: f = src.at(f0+k*sp)
        kk = o.get("kick", 0)*math.exp(-t/0.16); z0, z1 = o.get("z", (1.0, 1.0)); f = move(f, (z0+(z1-z0)*k/max(N-1, 1))*(1+0.035*kk+(0.012 if o.get("kick") else 0)), wob(t*11, i)*20*kk*W/1920, wob(t*11, i+50)*16*kk*W/1920, wob(t*9, i+90)*0.7*kk)
        g = grade(f, lk, a0+k) if p else f; fl = o.get("flash", 0)*math.exp(-t/0.05); g = np.clip(g+fl, 0, 1) if fl > .004 else g; q.stdin.write((g*255+0.5).astype(np.uint8).tobytes())
    q.stdin.close(); q.wait(); return i
if __name__ == "__main__":
    lo, hi = (float(sys.argv[2]), float(sys.argv[3])) if len(sys.argv) > 3 else (0, 1e9); w = f"{S_}/cut_{W}"; os.makedirs(w, exist_ok=True); J = [(i, w) for i, e in enumerate(E) if lo <= e[0] < hi]
    with mp.Pool(int(os.environ.get("EP", "3"))) as P:
        for i in P.imap_unordered(seg, J): pass
    open(f"{w}/list.txt", "w").write("".join(f"file '{i:03d}.mp4'\n" for i in range(len(E)) if os.path.exists(f"{w}/{i:03d}.mp4"))); print("好了", len(J), "段，全长", E[-1][0]+E[-1][1], "拍")
