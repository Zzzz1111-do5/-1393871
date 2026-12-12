# 全面大战场——宣传片后期（tools/trailer/blender_trailer.py 渲好的帧 → 成片）：
#   放大到 1920 × 1080、调色（暖、S 曲线、暗角、胶片颗粒）、2.39:1 宽银幕黑边、字幕（淡入淡出）、开炮 / 爆炸那一下白闪，
#   配乐和音效用 numpy 现合成（低音铺底、心跳鼓点、「轰——」的重音、炮声、喷气呼啸、旋翼、爆炸），ffmpeg 合成 mp4
#   用法：python3 -I tools/trailer/blender_post.py <帧目录> <输出目录>
import math, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
from scipy.signal import lfilter, butter
import subprocess, wave

SRC, DST = sys.argv[1], sys.argv[2]
os.makedirs(os.path.join(DST, "final"), exist_ok=True)
W, H, FPS = 1920, 1080, 24
BAR = int((H - W / 2.39) / 2)   # 宽银幕黑边
SHOTS = [("dunes", 108), ("advance", 120), ("fire", 96), ("jet", 96), ("helis", 120), ("boom", 132), ("hero", 180)]
END = 96   # 片尾字卡帧数
START = {}
acc = 0
for k, n in SHOTS:
    START[k] = acc
    acc += n
TOTAL = acc + END
FIRE_F = START["fire"] + 52
BOOM_F = START["boom"] + 22
HERO_FIRE = START["hero"] + 96
JET_NEAR = START["jet"] + 52

FONT = "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc"


def font(sz):
    return ImageFont.truetype(FONT, sz, index=0)


# 字幕：（开始帧, 结束帧, 文字, 字号, 字距, 位置 y 比例）
TITLES = [
    (24, 100, "黄沙之上　战火将起", 46, 14, 0.5),
    (START["advance"] + 30, START["advance"] + 112, "钢　铁　洪　流", 72, 18, 0.5),
    (START["jet"] + 14, START["jet"] + 44, "制　空", 84, 24, 0.5),
    (START["helis"] + 40, START["helis"] + 112, "低　空　突　击", 72, 18, 0.5),
    (START["boom"] + 60, START["boom"] + 126, "陆　空　一　体", 72, 18, 0.5),
]


def grade(x):
    x = np.clip(x, 0, 1)
    x = np.clip(0.46 + (x - 0.46) * 1.12, 0, 1)
    x = x * x * (3 - 2 * x) * 0.3 + x * 0.7
    l = (0.2126 * x[..., 0] + 0.7152 * x[..., 1] + 0.0722 * x[..., 2])[..., None]
    x = x + (1 - l) ** 2 * np.array([0.0, 0.004, 0.02]) + l ** 2 * np.array([0.03, 0.01, -0.02])   # 暗部微冷、亮部暖
    return np.clip(x, 0, 1)


yy, xx = np.mgrid[0:H, 0:W]
VIG = (1 - 0.45 * np.clip(np.sqrt(((xx - W / 2) / (W / 2)) ** 2 + ((yy - H / 2) / (H / 2)) ** 2) / math.sqrt(2) - 0.3, 0, 1) ** 1.5)[..., None]
RNG = np.random.default_rng(3)


def draw_title(im, s, size, track, yk, a):
    if a <= 0:
        return
    f = font(size)
    w = sum(f.getlength(c) for c in s) + track * (len(s) - 1)
    x0, y0 = (W - w) / 2, H * yk
    lay = Image.new("RGBA", im.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(lay)
    x = x0
    sw = max(1, int(size * 0.03))
    for c in s:
        d.text((x, y0), c, font=f, fill=(250, 244, 232, 255), anchor="lm", stroke_width=sw, stroke_fill=(250, 244, 232, 255))
        x += f.getlength(c) + track
    glow = lay.filter(ImageFilter.GaussianBlur(18))
    sh = Image.new("RGBA", im.size, (0, 0, 0, 0))
    sh.putalpha(lay.split()[3].filter(ImageFilter.GaussianBlur(10)).point(lambda v: int(v * 0.7)))
    for L_, k in ((sh, 0.8), (glow, 0.35), (lay, 1.0)):
        al = L_.split()[3].point(lambda v: int(v * k * a))
        L_ = L_.copy()
        L_.putalpha(al)
        im.alpha_composite(L_)


def fade(f, f0, f1, ramp=8):
    if f < f0 or f > f1:
        return 0.0
    return min(1.0, (f - f0) / ramp, (f1 - f) / ramp)


def shot_of(f):
    for k, n in SHOTS:
        if START[k] <= f < START[k] + n:
            return k, f - START[k]
    return "end", f - acc


def load_frame(k, i):
    p = os.path.join(SRC, k, "%04d.png" % i)
    im = Image.open(p).convert("RGB").resize((W, H), Image.LANCZOS)
    im = im.filter(ImageFilter.UnsharpMask(radius=1.6, percent=55, threshold=2))
    return np.asarray(im).astype(np.float32) / 255.0


def make_frames():
    last = None
    for f in range(TOTAL):
        out = os.path.join(DST, "final", "%05d.jpg" % f)
        if os.path.exists(out):
            continue
        k, i = shot_of(f)
        if k == "end":   # 片尾：最后一幕定格、慢慢糊、压暗，字卡出来
            if last is None:
                last = load_frame("hero", SHOTS[-1][1] - 1)
            u = i / END
            base = Image.fromarray((grade(last) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2 + 10 * u))
            x = np.asarray(base).astype(np.float32) / 255.0 * (1 - 0.72 * min(1, u * 2.2))
        else:
            x = grade(load_frame(k, i))
            if k == "dunes":
                x = x * min(1.0, i / 20.0)   # 开场从黑淡入
        x = x * VIG
        for ff, strength in ((FIRE_F, 0.55), (BOOM_F, 0.45), (HERO_FIRE, 0.4)):   # 开炮 / 爆炸：白闪两帧
            if 0 <= f - ff < 3:
                x = x + (1 - x) * strength * (1 - (f - ff) / 3)
        x = x + RNG.normal(0, 0.012, (H, W, 1)).astype(np.float32)
        x[:BAR] = 0
        x[H - BAR:] = 0
        im = Image.fromarray((np.clip(x, 0, 1) * 255 + 0.5).astype(np.uint8)).convert("RGBA")
        for (f0, f1, s, sz, tr, yk) in TITLES:
            draw_title(im, s, sz, tr, yk, fade(f, f0, f1))
        if k == "end":
            a1 = fade(i, 10, END + 50, 14)
            draw_title(im, "全　面　大　战　场", 128, 30, 0.47, a1)
            draw_title(im, "坦克 · 战机 · 直升机　同一片战场", 40, 10, 0.60, fade(i, 26, END + 50, 14))
            draw_title(im, "R O B L O X", 26, 6, 0.70, fade(i, 40, END + 50, 14) * 0.8)
        im.convert("RGB").save(out, quality=94)
        if f % 48 == 0:
            print("帧", f, "/", TOTAL, flush=True)


# ---------------------------------------------------------------- 声音（44.1 kHz 立体声）
SR = 44100
NS = int(TOTAL / FPS * SR) + SR


def T(f):
    return f / FPS


def lp(x, hz, order=2):
    b, a = butter(order, min(hz / (SR / 2), 0.99), "low")
    return lfilter(b, a, x)


def hp(x, hz, order=2):
    b, a = butter(order, hz / (SR / 2), "high")
    return lfilter(b, a, x)


def env(n, att, dec):
    t = np.arange(n) / SR
    return np.minimum(1, t / max(att, 1e-4)) * np.exp(-t / dec)


def add(buf, t0, sig, gain=1.0, pan=0.0):
    i = int(t0 * SR)
    if i >= len(buf):
        return
    s = sig[: len(buf) - i] * gain
    buf[i:i + len(s), 0] += s * math.sqrt(0.5 * (1 - pan))
    buf[i:i + len(s), 1] += s * math.sqrt(0.5 * (1 + pan))


rng = np.random.default_rng(11)


def noise(n):
    return rng.normal(0, 1, n)


def braam(dur=3.2, root=55.0):
    # 「轰——」：低音铜管味的锯齿和弦 + 次低音下滑 + 一点噪声起音
    n = int(dur * SR)
    t = np.arange(n) / SR
    s = np.zeros(n)
    for m, g in ((1, 1.0), (1.5, 0.55), (2, 0.5), (3, 0.18)):
        for det in (-0.6, 0.0, 0.7):
            ph = 2 * np.pi * (root * m + det) * t
            s += g * (2 * ((ph / (2 * np.pi)) % 1) - 1)
    s = lp(s, 380 + 900 * np.exp(-t[-1] * 0), 2) * 0.12
    s = lp(s, 700)
    sub = np.sin(2 * np.pi * (48 - 14 * t / dur) * t) * 0.9
    e = env(n, 0.01, dur * 0.42)
    hit = lp(noise(n), 1400) * env(n, 0.002, 0.12) * 0.6
    return (s + sub) * e + hit


def boom(dur=2.6, crack=0.9):
    n = int(dur * SR)
    t = np.arange(n) / SR
    c = hp(noise(n), 1200) * env(n, 0.0005, 0.03) * crack
    body = lp(noise(n), 420) * env(n, 0.003, 0.45) * 2.4
    sub = np.sin(2 * np.pi * (62 * np.exp(-t * 2.2) + 28) * t) * env(n, 0.002, 0.7) * 1.3
    tail = lp(noise(n), 260) * env(n, 0.2, 1.1) * 0.8
    return c + body + sub + tail


def make_audio():
    buf = np.zeros((NS, 2))
    tot = TOTAL / FPS
    t = np.arange(NS) / SR
    # 铺底：55 Hz 加五度，慢慢涨；风声（开场）
    pad = (np.sin(2 * np.pi * 55 * t) + 0.5 * np.sin(2 * np.pi * 82.4 * t) + 0.3 * np.sin(2 * np.pi * 110.3 * t + np.sin(t * 0.7)))
    pe = np.clip(t / 4.0, 0, 1) * (0.25 + 0.2 * np.clip((t - 4.5) / 25, 0, 1)) * np.clip((tot - 1.2 - t) / 1.5, 0.15, 1)
    pad = lp(pad * pe, 300) * 0.5
    buf[:, 0] += pad
    buf[:, 1] += pad
    wind = lp(hp(noise(NS), 200), 900) * 0.18 * (0.5 + 0.5 * np.sin(t * 0.8)) * np.clip(1 - (t - 3.5) / 2, 0.15, 1)
    buf[:, 0] += wind
    buf[:, 1] += np.roll(wind, 900)
    # 心跳鼓点：从「钢铁洪流」起，越来越密，到爆炸前停
    tb = T(START["advance"])
    te = T(BOOM_F) - 0.6
    x = tb
    k = 0
    while x < te:
        n = int(0.5 * SR)
        tt = np.arange(n) / SR
        kick = np.sin(2 * np.pi * (70 * np.exp(-tt * 18) + 42) * tt) * env(n, 0.001, 0.16)
        add(buf, x, kick, 0.85)
        if k % 2 == 1:
            add(buf, x + 0.1, kick * 0.7, 0.6)
        prog = (x - tb) / (te - tb)
        x += 0.62 - 0.3 * prog
        k += 1
    # 重音：每段开头一记「轰——」
    for f in (START["advance"], START["jet"], START["helis"], START["hero"]):
        add(buf, T(f), braam(3.0), 0.55)
    # 坦克：发动机轰鸣（冲过来越来越响）、开炮
    n = SHOTS[1][1] / FPS
    m = int(n * SR)
    tt = np.arange(m) / SR
    eng = lp(noise(m), 160) * (1 + 0.6 * np.sin(2 * np.pi * 28 * tt)) * (0.2 + 0.9 * (tt / n) ** 2) * 1.4
    eng += lp(hp(noise(m), 600), 2500) * 0.12 * (tt / n) ** 2   # 履带嘎吱
    add(buf, T(START["advance"]), eng, 0.9)
    add(buf, T(FIRE_F), boom(3.0, 1.2), 1.0)
    add(buf, T(HERO_FIRE), boom(2.6, 0.9), 0.75, pan=0.3)
    # 喷气：远处的呼啸变近、过镜头那一下最响、音调往下掉（多普勒），声音从左甩到右
    n = SHOTS[3][1] / FPS + 1.5
    m = int(n * SR)
    tt = np.arange(m) / SR
    tc = (JET_NEAR - START["jet"]) / FPS
    prox = 1 / (1 + ((tt - tc) / 0.45) ** 2)
    roar = lp(noise(m), 700) * (0.3 + 2.2 * prox)
    whine_f = 2600 * (1 + 0.18 * np.tanh(-(tt - tc) * 3))
    whine = np.sin(2 * np.pi * np.cumsum(whine_f) / SR) * prox * 0.25
    jet = roar + whine
    for i_ch, pan in ((0, -1), (1, 1)):
        g = np.clip(0.5 + 0.5 * pan * np.tanh((tt - tc) * 2.5), 0.1, 1)
        s = jet * g
        i0 = int(T(START["jet"]) * SR)
        buf[i0:i0 + len(s), i_ch] += s[: len(buf) - i0] * 0.55
    # 直升机：旋翼「突突突」（每秒 17 下）
    n = SHOTS[4][1] / FPS
    m = int(n * SR)
    tt = np.arange(m) / SR
    chop = (0.5 + 0.5 * np.sin(2 * np.pi * 17 * tt)) ** 6
    heli = (lp(noise(m), 500) * chop * 1.6 + np.sin(2 * np.pi * 17 * tt) * chop * 0.6) * np.sin(np.pi * tt / n) ** 0.7
    add(buf, T(START["helis"]), heli, 0.8)
    # 爆炸：大的
    add(buf, T(BOOM_F), boom(4.5, 1.0), 1.25)
    add(buf, T(BOOM_F), braam(4.0, 49.0), 0.6)
    # 片尾：静一下，字出来时最后一记
    add(buf, T(acc + 10), braam(4.5, 41.2), 0.8)
    add(buf, T(acc + 10), boom(4.0, 0.3), 0.5)
    # 简单的混响：几路延迟
    rv = np.zeros_like(buf)
    for d, g in ((0.031, 0.32), (0.047, 0.28), (0.071, 0.22), (0.113, 0.16), (0.167, 0.1)):
        k = int(d * SR)
        rv[k:] += buf[:-k] * g
    buf = buf + lp(rv.T, 3000).T * 0.6
    buf = np.tanh(buf / (np.max(np.abs(buf)) * 0.6)) * 0.9   # 压一下（响一点、不爆）
    fade_out = np.clip((tot + 0.5 - t) / 1.2, 0, 1)[:, None]
    buf = buf * fade_out
    pcm = (np.clip(buf, -1, 1) * 32000).astype(np.int16)
    with wave.open(os.path.join(DST, "audio.wav"), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


if __name__ == "__main__":
    steps = sys.argv[3:] or ["frames", "audio", "mux"]
    if "frames" in steps:
        make_frames()
    if "audio" in steps:
        make_audio()
    if "mux" in steps:
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-framerate", str(FPS), "-i", os.path.join(DST, "final", "%05d.jpg"),
                        "-i", os.path.join(DST, "audio.wav"), "-c:v", "libx264", "-preset", "slow", "-crf", "17", "-pix_fmt", "yuv420p",
                        "-c:a", "aac", "-b:a", "256k", "-shortest", "-movflags", "+faststart", os.path.join(DST, "全面大战场_宣传片.mp4")], check=True)
        print("成片：", os.path.join(DST, "全面大战场_宣传片.mp4"))
