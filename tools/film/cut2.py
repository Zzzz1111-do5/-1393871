"""第二部片子的剪辑：按 shots2.ORDER 把合成好的帧接起来，1920×1080、24 帧（瞄准镜满屏高，其余上下黑边），开头淡入、结尾淡出、片名。
FILM=… python cut2.py out.mp4 [wav=mix.wav] [crf=15] [src=c2] [low=1]   low=1：缺帧用最近的一张顶上（看样片用）"""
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
def main():
    tl, n = timeline(); nt = int(TITLE*FPS); wav = A.get("wav"); cmd = ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgr24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-"]+(["-i", wav, "-c:a", "aac", "-b:a", "320k", "-shortest"] if wav else [])+["-c:v", "libx264", "-preset", A.get("preset", "slow"), "-crf", A.get("crf", "15"), "-pix_fmt", "yuv420p", "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-movflags", "+faststart", sys.argv[1]]; p = subprocess.Popen(cmd, stdin=subprocess.PIPE); miss = []
    for k, t0, m in tl:
        have = sorted(int(os.path.basename(q)[:4]) for q in glob.glob(f"{SRC}/{k}/[0-9]*.*g") if ".tmp" not in q)
        for i in range(m):
            q = next((f"{SRC}/{k}/{i:04d}.{e}" for e in ("png", "jpg") if os.path.exists(f"{SRC}/{k}/{i:04d}.{e}")), None)
            if q is None:
                miss.append((k, i))
                if low and have: j = min(have, key=lambda a: abs(a-i)); q = next(f"{SRC}/{k}/{j:04d}.{e}" for e in ("png", "jpg") if os.path.exists(f"{SRC}/{k}/{j:04d}.{e}"))
            y = np.zeros((H, W, 3), np.uint8)
            if q: a = cv2.imread(q); a = a if a.shape[1] == W else cv2.resize(a, (W, int(round(a.shape[0]*W/a.shape[1]/2))*2), interpolation=cv2.INTER_CUBIC); o = (H-a.shape[0])//2; y[o:o+a.shape[0]] = a
            g = min(max((t0+i)/(1.4*FPS), 0), 1)*min(max((n-1-(t0+i))/(1.7*FPS), 0), 1)
            if g < 1: y = (y.astype(np.float32)*g**1.4+0.5).astype(np.uint8)
            p.stdin.write(y.tobytes())
    for y in title(nt): p.stdin.write(y.tobytes())
    p.stdin.close(); p.wait(); print("帧", n+nt, "秒", (n+nt)/FPS, "缺", len(miss), miss[:5])
if __name__ == "__main__": main()
