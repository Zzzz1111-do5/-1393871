"""成片：各镜头按时间接起来，上下黑边（2.39:1）、字幕、混音 → MP4。
用法：FILM=… bpyenv/bin/python cut.py out.mp4 [crf=17] [mb=不超过多少兆] [from=秒 to=秒]
没合成完的镜头先拿试看帧顶着（会报出来），方便先看节奏"""
import os, sys, glob, json, math, subprocess, numpy as np, cv2
from PIL import Image, ImageDraw, ImageFont
F = os.environ["FILM"]; W, H, BAR = 1920, 1080, 138; FPS = 24; o = dict(a.split("=", 1) for a in sys.argv[2:])
CUT = [("s01", 120), ("s02a", 36), ("s02b", 36), ("s02c", 36), ("s03", 120), ("s04", 96), ("s05a", 54), ("s05b", 72), ("s06a", 48), ("s06b", 54), ("s06c", 48), ("s06d", 42), ("s07", 96), ("s07b", 70), ("s08", 76), ("s08b", 110), ("s09", 96), ("s10a", 60), ("s10b", 60), ("s10c", 72), ("s11", 72), ("s12", 158), ("s13", 108)]
V = json.load(open(F+"/audio/voice.json")); v = lambda k, a=0.0, b=None: (V[k][0]+a, V[k][1] if b is None else V[k][0]+b)
SUB = [(*v("cz01", 0, 2.75), "出发前，我数了一遍。"), (*v("cz01", 3.25), "三辆车，九个人。"), (*v("cz03"), "猎鹰，山鹰洞幺，已过线。"), (*v("ly01"), "猎鹰收到。保持联络。"), (*v("pz01"), "十一点方向……有反光。"), (*v("cz04"), "停！"), (*v("cz05"), "伏击！倒车，放烟！"), (*v("eh01"), "洞两履带断了！动不了了！"), (*v("cz06"), "十一点，坦克，穿甲弹！"), (*v("pz02"), "好！"), (*v("cz07"), "开炮！"),
       (*v("pz03"), "六辆……不，八辆。"), (*v("pz04"), "车长，撤不撤？"), (*v("cz08", 0, .62), "不撤。"), (*v("cz08", .72), "洞两还在后面。"), (*v("cz09", 0, 1.38), "猎鹰，猎鹰！"), (*v("cz09", 1.48), "请求空中支援！"), (*v("pz05"), "……没人回话。"), (*v("ly02"), "山鹰，抬头。"), (*v("cz10"), "山鹰，跟我上！"), (*v("cz11"), "天黑前，我又数了一遍。"), (*v("cz12", 0, 1.35), "九个人。"), (*v("cz12", 1.5), "一个都没少。")]
SUB = [(a, max(b+0.18, a+0.55), t) for a, b, t in SUB]; SUB = [(a, min(b, SUB[i+1][0]-0.02) if i+1 < len(SUB) else b, t) for i, (a, b, t) in enumerate(SUB)]
_f = {}
def font(n, s): return _f.setdefault((n, s), ImageFont.truetype(f"{F}/assets/font/{n}.ttf", s))
def text(t, f, sp=0.0):
    """一行字的不透明度图（字距 sp 像素）"""
    w = int(sum(f.getlength(c)+sp for c in t))+40; im = Image.new("L", (w, f.size*2), 0); d = ImageDraw.Draw(im); x = 20.0
    for c in t: d.text((x, f.size*0.35), c, font=f, fill=255); x += f.getlength(c)+sp
    return np.asarray(im, np.float32)/255
def over(I, a, cx, cy, al, col=(238, 236, 230)):
    h, w = a.shape; x, y = int(cx-w/2), int(cy-h/2); q = I[y:y+h, x:x+w].astype(np.float32); m = (a*al)[..., None]; I[y:y+h, x:x+w] = (q*(1-m)+np.array(col, np.float32)*m+0.5).astype(np.uint8)
C = {t: text(t, font("sans500", 38), 2.5) for _, _, t in SUB}; CAP = text("拂晓 05:40 · 无名沙海", font("sans400", 25), 6)
def pick(s, i):
    p = f"{F}/comp/{s}/{i:04d}.png"
    if os.path.exists(p): return p, True
    c = sorted(glob.glob(f"{F}/prev/fin/{s}/*.jpg")+glob.glob(f"{F}/prev/cq/{s}/*.jpg"), key=lambda q: abs(int(os.path.basename(q)[:-4])-i)); return (c[0] if c else None), False
def frames(t0, t1):
    n = 0; miss = {}
    for s, k in CUT:
        for i in range(k):
            t = n/FPS; n += 1
            if t < t0 or t >= t1: continue
            I = np.zeros((H, W, 3), np.uint8); p, ok = pick(s, i); miss[s] = miss.get(s, 0)+(not ok)
            if p: q = cv2.imread(p)[..., ::-1]; I[BAR:BAR+804] = q if q.shape[:2] == (804, W) else cv2.resize(q, (W, 804), interpolation=cv2.INTER_CUBIC)
            if t < 0.6: I = (I*(t/0.6)**1.5).astype(np.uint8)
            if s == "s01": al = np.interp(t, [.9, 1.5, 4.1, 4.7], [0, 1, 1, 0])*.82; al and over(I, CAP, 96+CAP.shape[1]/2-20, BAR+804-58, al)
            for a, b, x in SUB:
                if a-.04 <= t <= b: over(I, C[x], W/2, H-BAR/2, float(np.clip(min((t-a+.05)/.09, (b-t+.01)/.10), 0, 1)))
            yield I
    miss = {k: x for k, x in miss.items() if x}; print("还没合成好的帧：", miss or "没有", flush=True)
def main():
    out = sys.argv[1]; t0, t1 = float(o.get("from", 0)), float(o.get("to", 72.5)); wav = o.get("wav", F+"/audio/mix.wav"); q = ["-crf", o.get("crf", "17")]
    if "mb" in o: q += ["-maxrate", f"{int(float(o['mb'])*8e3/(t1-t0)*0.93)}k", "-bufsize", f"{int(float(o['mb'])*8e3/(t1-t0)*2)}k"]
    c = ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-", "-ss", str(t0), "-t", str(t1-t0), "-i", wav, "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p", "-c:v", "libx264", "-preset", o.get("preset", "slow"), *q, "-tune", "film", "-profile:v", "high", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-g", "48", "-c:a", "aac", "-b:a", "320k", "-movflags", "+faststart", "-shortest", out]
    P = subprocess.Popen(c, stdin=subprocess.PIPE)
    for I in frames(t0, t1): P.stdin.write(I.tobytes())
    P.stdin.close(); assert P.wait() == 0; print(out, round(os.path.getsize(out)/1e6, 1), "MB")
if __name__ == "__main__": main()
