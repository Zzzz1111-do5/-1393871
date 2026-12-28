"""第二部片子的剪辑：按 shots2.ORDER 把出好的小段（clip/<镜头>.mp4）接起来，1920×1080、24 帧（瞄准镜满屏高，其余上下黑边），开头淡入、结尾淡出、片名。
FILM=… python cut2.py out.mp4 [wav=mix.wav] [crf=16] [upto=s18] [w=1920] [low=1]   upto：只剪到这一镜（先发前半段用）；low=1：缺的镜头用低清小样顶上"""
import bpy, sys, os, subprocess, numpy as np, cv2, glob; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import shots2
F = os.environ["FILM"]; A = dict(a.split("=", 1) for a in sys.argv[2:]); SRC = f"{F}/{A.get('src', 'c2')}"; FPS = 24; W, H = 1920, 1080; TITLE = 4.6; low = "low" in A
def timeline():
    """[(镜头, 片中起点帧, 帧数)…]"""
    o = []; t = 0
    for k in shots2.ORDER: n = shots2.SH[k].n; o.append((k, t, n)); t += n
    return o, t
def title(n):
    from PIL import Image, ImageDraw, ImageFont
    f = ImageFont.truetype(F+"/assets/font/sans500.ttf", 62*2); s = "全面大战场"; gap = 46*2; w = [f.getlength(c) for c in s]; im = Image.new("L", (W*2, H*2), 0); d = ImageDraw.Draw(im); x = W-(sum(w)+gap*(len(s)-1))/2
    for c, q in zip(s, w): d.text((x, H), c, font=f, fill=255, anchor="lm"); x += q+gap
    m = np.asarray(im.resize((W, H), Image.LANCZOS), np.float32)/255
    for i in range(n): t = i/FPS; a = min(max((t-0.9)/0.9, 0), 1)*min(max((TITLE-0.25-t)/0.8, 0), 1); a = a*a*(3-2*a); yield (np.repeat((m*a*0.93)[..., None], 3, 2)*255+0.5).astype(np.uint8)
def frames(k, n):
    """一个镜头的画面，一帧一帧给"""
    c = f"{F}/clip/{k}.mp4"; h = shots2.SH[k].hgt
    if not os.path.exists(c): c = f"{F}/clip_old/{k}.mp4"      # 正在重出的先用上一版
    if os.path.exists(c):
        p = subprocess.Popen(["ffmpeg", "-v", "error", "-i", c, "-f", "rawvideo", "-pix_fmt", "bgr24", "-"], stdout=subprocess.PIPE); m = W*h*3; i = 0
        while i < n:
            b = p.stdout.read(m)
            if len(b) < m: break
            yield np.frombuffer(b, np.uint8).reshape(h, W, 3); i += 1
        p.stdout.close(); p.wait()
        if i == n: return
        raise RuntimeError(f"{k} 只有 {i}/{n} 帧")
    q = sorted(glob.glob(f"{A.get('lowsrc', F+'/../f2/a')}/{k}/[0-9]*.jpg")) if low else []
    if not q: raise RuntimeError(k+" 还没出")
    im = [cv2.resize(cv2.imread(x), (W, h), interpolation=cv2.INTER_CUBIC) for x in q]; ix = [int(os.path.basename(x)[:4]) for x in q]
    for i in range(n): yield im[max([j for j in range(len(ix)) if ix[j] <= i] or [0])]
def main():
    tl, n = timeline(); upto = A.get("upto")
    if upto: i = [k for k, _, _ in tl].index(upto); tl = tl[:i+1]; n = tl[-1][1]+tl[-1][2]
    nt = 0 if upto else int(TITLE*FPS); wav = A.get("wav"); w2 = int(A.get("w", W)); vf = ["-vf", f"scale={w2}:-2:flags=lanczos"] if w2 != W else []
    cmd = ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgr24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-"]+(["-i", wav] if wav else [])+vf+(["-c:a", "aac", "-b:a", "320k", "-shortest"] if wav else [])+["-c:v", "libx264", "-preset", A.get("preset", "slow"), "-crf", A.get("crf", "16"), "-pix_fmt", "yuv420p", "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-movflags", "+faststart", sys.argv[1]]; p = subprocess.Popen(cmd, stdin=subprocess.PIPE); fo = 0.5 if upto else 1.7
    for k, t0, m in tl:
        for i, a in enumerate(frames(k, m)):
            y = np.zeros((H, W, 3), np.uint8); o = (H-a.shape[0])//2; y[o:o+a.shape[0]] = a; g = min(max((t0+i)/(1.4*FPS), 0), 1)*min(max((n-1-(t0+i))/(fo*FPS), 0), 1)
            if g < 1: y = (y.astype(np.float32)*g**1.4+0.5).astype(np.uint8)
            p.stdin.write(y.tobytes())
    for y in (title(nt) if nt else ()): p.stdin.write(y.tobytes())
    p.stdin.close(); p.wait(); print("帧", n+nt, "秒", round((n+nt)/FPS, 2))
if __name__ == "__main__": main()
