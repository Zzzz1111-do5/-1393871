"""把微电影的体积烟火（CC0 体积爆炸 + fluid.py 自己算的黑烟、殉爆）渲成一格格的连续帧，给游戏的广告牌特效用（客户端 SimFx.lua）。
粒子画不了现场烤的图（官方文档只写了素材编号；论坛 5031488 有人试过不出画面），广告牌上的图能画。

  FILM=<微电影工作目录> python tools/models/fxsheet.py boom wreck cookoff [prev=目录] [q=62]      写 models/fx/<名>.fx

每种特效按太阳在镜头的哪边各渲一套（背后、右边、对面；左边的用右边那套左右翻过来）：战场的钟点是钉死的，太阳高 17.4°，运行时按镜头方向挑。
一格一帧，颜色存的是「除过不透明度」的，另存一张不透明度；头上一段 JSON 写格子大小、几帧、每帧第几秒、画面框对应多少米"""
import json, math, os, struct, sys, time
import numpy as np, cv2
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "film")); sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import volren as V, imgcodec as ic
F = os.environ.get("FILM", "."); OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "models", "fx"); EL = math.radians(17.4)
ss = lambda x, a, b: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))
def ramp(k): t = np.linspace(0, 1, 64)[:, None]; k = np.array(k, float); return np.concatenate([np.interp(t, k[:, 0], k[:, c]) for c in (1, 2, 3)], 1).astype(np.float64)
FIREBALL = ramp([[0, 0, 0, 0], [0.05, 0.05, 0.007, 0], [0.15, 0.36, 0.075, 0.003], [0.32, 1.5, 0.50, 0.03], [0.55, 4.6, 2.05, 0.20], [0.80, 9.5, 5.6, 1.1], [1, 14, 9.4, 3.0]])
GUNFIRE = ramp([[0, 0, 0, 0], [0.10, 0.03, 0.009, 0], [0.18, 0.30, 0.115, 0.004], [0.32, 1.5, 0.62, 0.03], [0.55, 4.6, 2.2, 0.20], [0.80, 9.5, 5.6, 1.1], [1, 14, 9.4, 3.0]])      # 炮口焰：快灭的那一段偏橙（偏红叠在灰烟上发粉）
SUN, SKY = np.array([1.62, 1.33, 0.98]) * 1.05, np.array([0.27, 0.29, 0.34])      # 和微电影战斗段一样的比例：太阳暖、天光冷
# 每种：几帧、多长（秒）、时间怎么铺（开头密）、画面框（宽 高，米；底边在地面以下多少米）、格子像素
SETS = dict(
    boom=dict(n=64, T=3.5, pw=1.3, t0=0.07, box=(15.6, 19.2), lo=-0.6, cell=(256, 256), az=(0, 90, 180)),
    cookoff=dict(n=48, T=3.0, pw=1.0, t0=1.9,      # 头两秒顶上那个圆疙瘩不要（起爆那一下用 boom 盖住），从喷火柱开始；画面框也只到 21 米，疙瘩在框外
         box=(11, 22), cx=1.6, lo=-0.8, cell=(128, 256), az=(90,), side=0.75, top=0.40),
    muzzle=dict(n=32, T=1.9, pw=1.55, t0=0.045, box=(19, 9.5), cx=5.6, lo=-0.1, cell=(256, 128), az=(0, 40, 90), view=True, top=0.10, side=0.82),      # 坦克炮：az = 炮管和视线的夹角（0 从炮后面看，90 正侧面）；炮口在离地 2.15 米
    smoke=dict(n=64, T=9.2, pw=1.5, lf=28, L0=5.2, box=(22, 11), cx=0.6, lo=-0.6, cell=(256, 128), az=(45, 135), yaws=(0, 140), sim="smoke1", side=0.78, top=0.18),      # 烟幕弹：头 28 帧炸开、堆成墙，后 36 帧是四秒一圈的翻滚
    trail=dict(n=48, T=2.0, pw=1.0, box=(50, 10), cx=-20.0, lo=-0.4, cell=(512, 128), az=(10, 45, 85), view=True, loop=True, side=0.88, top=0.12),      # 跑着的坦克身后那条扬尘（车在原点朝 +x，一秒九米）
    wash=dict(n=48, T=2.0, pw=1.0, box=(52, 13), lo=-0.4, cell=(512, 128), az=(45, 135), loop=True, sim="downwash", side=0.84, top=0.20),      # 直升机贴着沙地悬停吹起来的一圈
    wreck=dict(n=48, T=4.0, pw=1.0, box=(34, 32), cx=10.0, lo=-0.5, cell=(256, 256), az=(90, 180), loop=True, top=0.30, side=0.70))
def volume(name, t):
    if name == "boom":
        size = 14.0; d = t + SETS[name]["t0"]; sp = 1.35; fr = 1.0 + d * 30 * sp
        return V._expl(GE.at(min(fr, 188.0)), size, cool=float(1 - 0.90 * ss(d, 0.35, 1.75 * (size / 13) ** 0.5)), base=0.75), dict(sig=1.7, alb=(0.36, 0.28, 0.20), fire=2.3 * (0.40 + 0.60 * math.exp(-(d / 0.38) ** 2)), glow=1.2 * math.exp(-d / 0.25), colors=FIREBALL)
    if name == "muzzle":
        t = t + SETS[name]["t0"]      # 头 0.06 秒用慢镜头那份（一秒一千五百帧），后面接 24 帧一秒的
        v = SIM["muzzle_slow"].at(min(t * 1500, 89)) if t < 0.06 else SIM["muzzle"].at((t - 0.06) * 24); return v, dict(sig=0.75, alb=(0.52, 0.50, 0.47), alb2=(0.64, 0.475, 0.30), fire=3.4 * math.exp(-t / 0.14), glow=1.6 * math.exp(-t / 0.05), colors=GUNFIRE)
    s = SIM[name]
    if name == "wash":
        f, L, c = t * 24, 48, 24; k = np.clip((f - (L - c)) / c, 0, 1); q = s.at(26 + f, soft=0.14)
        if k > 0: b = s.at(26 + f - L if f >= L - 26 else 0, soft=0.14); q = dict(q, d=q["d"] * (1 - k) + b["d"] * k)
        return q, dict(sig=0.10, alb=(0.64, 0.475, 0.30), alb2=(0.64, 0.475, 0.30), fire=0.0, glow=0.0, colors=FIREBALL)
    if name == "trail":
        f, L, c = t * 24, 48, 22; k = np.clip((f - (L - c)) / c, 0, 1); q = s.at(44 + f)
        if k > 0: b = s.at(44 + f - L); q = dict(q, d=q["d"] * (1 - k) + b["d"] * k)
        return q, dict(sig=0.62, alb=(0.64, 0.475, 0.30), alb2=(0.64, 0.475, 0.30), fire=0.0, glow=0.0, colors=FIREBALL)
    if name == "smoke":
        S = SETS[name]; f = t * 24; L = (S["T"] - S["L0"]) * 24; c = 28; k = np.clip((f - S["L0"] * 24 - (L - c)) / c, 0, 1); q = s.at(min(f, s.n - 1), soft=0.16)
        if k > 0: b = s.at(f - L, soft=0.16); w = q["d"] * (1 - k) + b["d"] * k; q = dict(q, d=w, m=(q["d"] * q["m"] * (1 - k) + b["d"] * b["m"] * k) / np.maximum(w, 1e-5))
        z = (np.arange(q["d"].shape[0]) + 0.5) * s.h; q = dict(q, d=q["d"] * np.clip(z / 0.8, 0.12, 1).astype(np.float32)[:, None, None])      # 贴地铺开的那薄薄一层从侧面看是条亮线，压淡
        return q, dict(sig=0.42 + 0.45 * float(ss(t, 1.2, 3.5)), alb=(0.88, 0.88, 0.87), alb2=(0.88, 0.88, 0.87), fire=0.0, glow=0.0, colors=FIREBALL)
    if name == "wreck":      # 从长模拟里截四秒，头一秒和尾巴后面那一秒交叉淡化，接成一圈
        a, L, c = t * 24, 96, 24; q = s.at(a + 30); 
        if a < c: k = a / c; b = s.at(a + 30 + L); w = b["d"] * (1 - k) + q["d"] * k; m = (b["d"] * b["m"] * (1 - k) + q["d"] * q["m"] * k) / np.maximum(w, 1e-5); q = dict(q, d=w, f=b["f"] * (1 - k) + q["f"] * k, m=m)
        return q, dict(sig=0.55, alb=(0.075, 0.068, 0.062), alb2=(0.42, 0.33, 0.235), fire=3.0, glow=0.4, colors=FIREBALL)
    return s.at(min((t + SETS[name]["t0"]) * 24, s.n - 1)), dict(sig=0.62, alb=(0.13, 0.115, 0.10), alb2=(0.13, 0.115, 0.10), fire=1.5, glow=0.5, colors=FIREBALL)
def frame(name, S, t, az, seed, yw=0.0):
    """az：太阳在哪边（度）：0 = 镜头背后（照亮正面），90 = 右边，180 = 正对着镜头"""
    w, h = S["box"]; W, H = S["cell"]; D = 600.0; cy = S["lo"] + h / 2; e = math.radians(4.0); fwd = np.array([0, math.cos(e), -math.sin(e)]); right = np.array([1.0, 0, 0]); up = np.cross(right, fwd); sv = math.sin(math.radians(az)) if S.get("view") else 1.0; yaw = math.radians(90 - az) if S.get("view") else math.radians(yw); ro = np.array([S.get("cx", 0.0) * sv, 0, cy]) - fwd * D; a = math.radians(65 if S.get("view") else az); sun = np.array([math.sin(a) * math.cos(EL), -math.cos(a) * math.cos(EL), math.sin(EL)])
    v, k = volume(name, t); m = 2; cam = dict(ro=ro, right=right, up=up, fwd=fwd, tanx=w / 2 / D, tany=h / 2 / D); r = V.render(cam, np.full((H * m, W * m), 4000.0, np.float32), v, (0, 0, 0), yaw, sun, SUN, SKY, step=0.9, g=0.45, seed=seed, **k); o = np.zeros((H * m, W * m, 4), np.float32)
    if r is not None: im, (x0, y0, x1, y1) = r; o[y0:y1, x0:x1] = im
    o = cv2.resize(o, (W, H), interpolation=cv2.INTER_AREA); o[..., 3] = np.maximum(o[..., 3], np.minimum(o[..., :3].max(-1) * 0.75, 0.96))      # 火自己发光、几乎不挡光：按亮度补一点不透明度，不然叠在亮沙地上发粉
    e_ = np.maximum(ss(np.abs((np.arange(W) + 0.5) / W * 2 - 1), 1.0, S.get("side", 0.90))[None], 0) * ss((np.arange(H) + 0.5) / H, 0.0, S.get("top", 0.08))[:, None]; return o * e_[..., None].astype(np.float32)      # 画面框的边上淡出
def tone(c):
    """线性 → 屏幕：亮处慢慢收（火不会一片死白）"""
    c = c * 1.15; x = c.max(-1, keepdims=True); y = np.where(x > 0.55, 0.55 + 0.45 * (1 - np.exp(-(x - 0.55) / 0.75)), x); c = c / np.maximum(x, 1e-6) * y; w = ss(x, 2.2, 14.0) * 0.55; c = c * (1 - w) + y * np.array([1.0, 0.90, 0.62]) * w; c = c * np.array([1.0, 0.97, 0.90]) ** ss(x, 0.8, 2.0); return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.maximum(c, 1e-9) ** (1 / 2.4) - 0.055)
def fill(rgb, a):
    """没烟的地方用周围的颜色填平：好压，缩小、插值不带黑边"""
    from vehart import pull
    h, w = a.shape; n = 1 << max(h, w).bit_length() - (1 if max(h, w) & (max(h, w) - 1) == 0 else 0); R = np.zeros((n, n, 3), np.float32); M = np.zeros((n, n), np.float32); R[:h, :w] = rgb; M[:h, :w] = np.clip(a * 4, 0, 1); q = pull(R / 1.0, M) if M.max() > 0 else R; return q[:h, :w]
def make(name, q=62, prev=None, log=print):
    S = SETS[name]; n = S["n"]; W, H = S["cell"]; per = (1024 // W) * (1024 // H); loop = S.get("loop"); ts = [S["T"] * (i / n if loop else (i / (n - 1)) ** S["pw"]) for i in range(n)] if "lf" not in S else [S["L0"] * (i / S["lf"]) ** S["pw"] for i in range(S["lf"])] + [S["L0"] + (S["T"] - S["L0"]) * i / (n - S["lf"]) for i in range(n - S["lf"])]; ts = ts if loop else [max(t, 0.012) for t in ts]; t0 = time.time(); J = dict(name=name, n=n, cell=[W, H], cols=1024 // W, per=per, t=[round(t, 3) for t in ts], T=S["T"], loop=bool(loop), box=list(S["box"]), cx=S.get("cx", 0), lo=S["lo"], az=list(S["az"]), view=bool(S.get("view")), sheets=[]); J.update(dict(lf=S["lf"], var=len(S["yaws"])) if "lf" in S else {}); blob = []; off = 0
    for az, yw in [(a, y) for y in S.get("yaws", (0,)) for a in S["az"]]:
        fr = [frame(name, S, t, az, i, yw) for i, t in enumerate(ts)]; log(f"{name} 太阳 {az}°：{n} 帧，{time.time() - t0:.0f}s"); row = []
        for s in range(math.ceil(n / per)):
            im = np.zeros((1024, 1024, 3), np.float32); A = np.zeros((1024, 1024), np.float32)
            for j, o in enumerate(fr[s * per:(s + 1) * per]):
                x, y = j % (1024 // W) * W, j // (1024 // W) * H; a = o[..., 3]; c = tone(o[..., :3] / np.maximum(a, 1e-3)[..., None]) * 255; im[y:y + H, x:x + W] = fill(np.clip(c, 0, 255), a); A[y:y + H, x:x + W] = a
            b = ic.pack(ic.raw([*ic.ycc(im), np.clip(A, 0, 1) * 255], [ic.table(q), ic.table(q - 8, True), ic.table(q - 8, True), ic.table(q)])); blob.append(b); row.append([off, len(b)]); off += len(b)
            if prev: bg = np.array([200, 176, 150.])[None, None] * (0.75 + 0.25 * np.linspace(0, 1, 1024)[:, None, None]); cv2.imwrite(f"{prev}/{name}_{az}_{s}{'' if not yw else f'_{yw}'}.jpg", (im * A[..., None] + bg * (1 - A[..., None]))[..., ::-1], [1, 90])
        J["sheets"].append(row)
    j = json.dumps(J, separators=(",", ":")).encode(); os.makedirs(OUT, exist_ok=True); open(f"{OUT}/{name}.fx", "wb").write(b"FX1" + struct.pack("<I", len(j)) + j + b"".join(blob)); log(f"{name}：{len(blob)} 张图，{(off + len(j)) // 1024}K，{time.time() - t0:.0f}s")
if __name__ == "__main__":
    o = dict(a.split("=") for a in sys.argv[1:] if "=" in a); names = [a for a in sys.argv[1:] if "=" not in a]; GE = V.Explosion(f"{F}/assets/vdb/ge_np"); SIM = {k: V.SimVol(f"{F}/sim/{o.get('sim', SETS.get(k, {}).get('sim', k))}") for k in names + (["muzzle_slow"] if "muzzle" in names else []) if k != "boom"}
    if "one" in o:      # 只看几帧：one=秒,秒,…
        for nm in names:
            T = [float(x) for x in o["one"].split(",")]; rows = []
            for az in SETS[nm]["az"]:
                r = []
                for t in T: f = frame(nm, SETS[nm], t, az, 1); a = f[..., 3:]; c = tone(f[..., :3] / np.maximum(a, 1e-3)) * 255; bg = np.array([205, 182, 156.]); r.append(np.clip(c * a + bg * (1 - a), 0, 255))
                rows.append(np.concatenate(r, 1))
            cv2.imwrite(o.get("prev", ".") + f"/{nm}_one.jpg", np.concatenate(rows)[..., ::-1].astype(np.uint8), [1, 90])
        sys.exit()
    for nm in names: make(nm, int(o.get("q", 62)), o.get("prev"), lambda *x: print(*x, flush=True))
