"""宣传图：按片子里的机位单出一张大图（16:9、几乎没有拖影、不加颗粒、图上没有字）。
FILM=… PY=带 bpy 的 Python
$PY still.py r 名字 …      渲底图到 $FILM/still/<名字>/
$PY still.py c 名字 …      合成烟火、调色 → $FILM/still/<名字>.png（宽 3840）和 <名字>_1080.png
$PY still.py list          有哪些"""
import sys, os, math, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
F = os.environ.get("FILM", ""); W0 = int(os.environ.get("STILLW", "3840")); OUT = os.environ.get("STILLDIR", F+"/still")
# 名字: 镜头, 第几帧, 焦距倍数, 快门（直升机的桨要留一点拖影）, 对准谁放在画面哪儿 (车号, 离地米, 横 0～1, 竖 0～1), 采样, 曝光再乘多少
L = {
    "99A冲锋": ("s21", 17, 1.50, 0.10, ("103", 1.3, 0.47, 0.60), 24, 1.0),
    "99A开炮": ("c02", 71, 1.22, 0.0, ("C2", 1.5, 0.25, 0.63), 24, 1.0),
    "火星四溅": ("h04", 33, 1.15, 0.10, ("114", 1.6, 0.50, 0.68), 24, 1.0),
    "102中弹": ("s18", 60, 0.93, 0.0, ("102", 1.6, 0.50, 0.66), 24, 1.0),
    "炮塔掀飞": ("s29", 48, 2.50, 0.0, ("F10", 5.0, 0.55, 0.56), 24, 1.0),
    "三连杀俯拍": ("s32", 64, 1.00, 0.0, None, 24, 1.0),
    "卡52爆炸": ("h05", 46, 2.00, 0.22, ("KA1", 1.0, 0.48, 0.50), 24, 1.0),
    "卡52坠落": ("h05", 74, 1.60, 0.22, ("KA1", 3.0, 0.50, 0.55), 24, 1.0),
    "铠甲开火": ("s22", 42, 0.95, 0.0, ("P1", 2.6, 0.50, 0.62), 24, 1.0),
    "红旗冷发射": ("h03", 84, 1.00, 0.0, ("H1", 1.5, 0.50, 0.80), 24, 1.0),
    "红旗转移": ("h06", 55, 1.50, 0.08, ("H1", 1.8, 0.72, 0.60), 24, 1.0),
    "直10编队": ("s30", 50, 1.38, 0.22, ("Z1", 2.0, 0.76, 0.44), 24, 1.0),
    "直10开火": ("s31", 44, 1.25, 0.22, ("Z2", 2.0, 0.32, 0.64), 24, 1.0),
    "T90M出击": ("s05", 47, 1.22, 0.10, ("R1", 1.2, 0.60, 0.58), 24, 1.0),
    "99A阵地": ("s02", 6, 1.40, 0.0, ("114", 1.2, 0.52, 0.62), 24, 1.0),
    "T72顶棚": ("s27", 64, 1.30, 0.10, ("F9", 1.8, 0.56, 0.58), 24, 1.0),
    "侦察机击落": ("s23", 46, 0.95, 0.12, None, 24, 1.0),
    "炮火覆盖": ("s26", 64, 1.90, 0.0, ("P1", 2.0, 0.42, 0.66), 24, 1.0),
    "坦克连": ("c01", 44, 1.90, 0.08, ("C2", 1.0, 0.56, 0.62), 24, 1.0),
    "沙脊齐射": ("s08", 35, 0.82, 0.0, ("104", 1.6, 0.76, 0.62), 24, 1.0),
    "黄昏": ("s36", 60, 1.30, 0.0, ("102", 2.0, 0.30, 0.58), 28, 1.25),
}
# ---------------------------------------------------------------- 专门摆的主视觉：用同一个战场、同样的车，机位和直升机另外摆（片子里没有这些镜头）
class Fly:
    """按给定航向平飞的直-10：p0 位置、az 航向（度）、v 米每秒"""
    def __init__(s, T0, p0, az, v=44.0, bank=0.0, nose=-7.0, seed=0): s.T0 = T0; s.p0 = np.array(p0, float); s.a = math.radians(az); s.v = v; s.bank = bank; s.nose = nose; s.seed = seed; s.K = dict(half=(3.2, 7.4, 4.0)); s.dead = None
    def p(s, T): return s.p0+np.array([math.cos(s.a), math.sin(s.a), 0])*s.v*(T-s.T0)
    def pose(s, T): from battle import tr, rz, rx, ry; return tr(*s.p(T))@rz(s.a-math.pi/2)@rx(math.radians(s.nose))@ry(math.radians(s.bank))@tr(0, 0, -2.0)
    def hull(s, T): return s.pose(T)
class Shift:
    """把一辆车的路挪到别处、转个角度：摆队形用"""
    def __init__(s, P, q0, d, th): s.P = P; s.q0 = np.asarray(q0, float); s.d = np.asarray(d, float); s.th = th; c, n = math.cos(th), math.sin(th); s.R = np.array([[c, -n], [n, c]])
    def at(s, u): q, a = s.P.at(u); return (np.asarray(q)-s.q0)@s.R.T+s.q0+s.d, a+s.th
    def back(s, x, y): w = (np.stack([np.asarray(x, float), np.asarray(y, float)], -1)-s.q0-s.d)@s.R+s.q0; return w[..., 0], w[..., 1]
    def project(s, x, y, lim=8.0): return s.P.project(*s.back(x, y), lim)      # 扬尘、车辙按世界坐标反查路在哪
    def near(s, x, y): return s.P.near(*[float(q) for q in s.back(x, y)])
    @property
    def p(s): return (s.P.p-s.q0)@s.R.T+s.q0+s.d
    @property
    def a(s): return s.P.a+s.th
    def __getattr__(s, k): return getattr(s.__dict__["P"], k)
def place(T, lead, F):
    """T 时刻让 F 里的车站到 lead 的 (前, 右) 米处，车头再偏几度；速度、瞄着谁还是自己的"""
    from battle import UN, EV; q = UN[lead].pos(T, 0)[:2].copy(); d = UN[lead].hull(T)[:3, 1]; d = np.array([d[0], d[1]])/math.hypot(d[0], d[1]); r = np.array([d[1], -d[0]])
    for k, (f, g, th) in F.items():
        u = UN[k]; q0 = u.pos(T, 0)[:2].copy(); m = q+d*f+r*g-q0; u.legs = [(l[0], Shift(l[1], q0, m, math.radians(th)), *l[2:]) for l in u.legs]; u._c = {}
        for e in EV:
            if e["who"] == k: e["muz"] = np.asarray(e["muz"], float)+np.array([m[0], m[1], 0])      # 炮口焰跟着车走
DUSK = dict(sky="belfast_sunset_puresky_8k", sun=(222.0, 4.2), sun_c=(1.0, 0.50, 0.24), sun_e=4.4)
def aimcam(p, az, el, lens):
    """机位 p，朝方位 az、仰角 el（度）看"""
    import shots2; a, e = math.radians(az), math.radians(el); return shots2.look(p, np.array(p, float)+100*np.array([math.cos(a)*math.cos(e), math.sin(a)*math.cos(e), math.sin(e)])), lens
def posters():
    """名字 → 镜头。T：战场时间；Z：四架直-10 摆在哪（离机位多远、方位、比机位高多少）"""
    import shots2, fx2, battle as B; from battle import UN; from shots2 import gz, CO, IF
    def at(u, T, f, r, h): q = UN[u].pos(T, 0); d = UN[u].hull(T)[:3, 1]; d = np.array([d[0], d[1]])/math.hypot(d[0], d[1]); p = q[:2]+d*f+np.array([d[1], -d[0]])*r; return np.array([p[0], p[1], gz(*p)+h])
    def mk(name, T, p, az, el, lens, Z=(), hd=111.0, like="c02", **k):
        for i, z in enumerate(Z): a = math.radians(z[1]); UN[f"Z{i+1}"] = Fly(T, p+np.array([math.cos(a)*z[0], math.sin(a)*z[0], z[2]]), hd+(z[3] if len(z) > 3 else 0), bank=(z[4] if len(z) > 4 else 0), seed=i)
        kw = dict(nearr=150, trackr=260, tracks=CO, dustk=2.0, _mesh=dict(near=1.2, nr=1300)); kw.update(k); shots2.add(name, T, 0.2, lambda t: aimcam(p, az, el, lens), CO+IF, extra=(lambda st: [st.z10(UN[f"Z{i+1}"].pose) for i in range(len(Z))]) if Z else None, **kw); fx2.AMB[name] = fx2.amb(2, 260, 0.45)
    n = CUR[0]
    if n in ("主视觉_横队", "主视觉_落日"): place(400.045, "C1", dict(C2=(-2.6, -27.4, -16), C3=(-10.7, -110, 7), C4=(-42, -62.6, -22), C5=(-46.7, -167, 4), C6=(-60, -117, -12), C7=(-200, -300, 0), C8=(-110, -238, 10), I1=(-99, -163, -8), I2=(-48, -240, 6), I3=(-190, -120, -15), I4=(-230, -200, 0)))      # 开炮的 C3 右边是空的，别像在打自己人
    if n == "主视觉_横队": mk(n, 400.045, at("C1", 400, 17, 12, 1.5), 233, 7.5, 31, [(195, 240.5, 34, 4, 3), (262, 232.0, 38, -3, -2)])
    if n == "主视觉_落日": mk(n, 400.045, at("C1", 400, 18, 13, 1.5), 233, 7.5, 31, [(205, 232.0, 36, 4, 3), (275, 222.5, 40, -3, -2)], like="s36", **DUSK); fx2.OV_[n] = dict(ex=0.50, sat=1.12, gain=(1.065, 0.965, 0.95))
    if n == "主视觉_迎面":
        place(397.5, "C4", dict(C3=(-20, 14, 10), C5=(-38, -31, -9), C2=(-62, 1, 5), C6=(-95, -35, -14), C1=(-118, 11, -6), C7=(-150, -70, 3), C8=(-182, -19, 12), I1=(-74, -56, -11), I2=(-165, 61, 8), I3=(-236, 24, -5), I4=(-250, -96, 6)))
        mk(n, 397.5, at("C4", 397.5, 21.5, 5.6, 1.35), 284, 8.0, 35, [(200, 295.5, 33, 5, 4), (268, 287.5, 37, -4, -3)], sun=(297.0, 10.0), tracks=[])
    if n == "主视觉_双机":
        place(396.0, "C5", dict(C4=(52, -68, 8), C6=(54, -126, -10), C3=(5, -146, 5), C7=(-56, -155, -6), C2=(-12, -227, 12), I1=(-82, -250, -8), C1=(-150, -300, 0), C8=(-170, -190, 4), I2=(-190, -330, 0), I3=(-210, -240, 0), I4=(-230, -290, 0)))
        q = at("C5", 396, 120, 0, 1.8); mk(n, 396.0, q, 238, 7.2, 50, [(172, 247.3, 32, 2, 3), (228, 237.0, 35, -4, -3)])      # 航向和坦克一样（111°），一起往前压
CUR = [""]
for n_ in ("主视觉_横队", "主视觉_迎面", "主视觉_双机", "主视觉_落日"): L[n_] = (n_, 0, 1.0, 0.22 if "迎面" not in n_ else 0.22, None, 24, 1.0)
def setup(n):
    """把镜头改成单张用的样子"""
    import shots2; from battle import UN; k, i, z, sh, aim, spp, ex = L[n.split("@")[0]]; q = float(n.split("@")[1]) if "@" in n else float(i); i = int(q); spp = int(os.environ.get("STILLSPP", spp)); CUR[0] = n.split("@")[0]; posters(); S = shots2.SH[k]; S.hgt = 1080; S.shutter = sh; S.T0 += (q-i)/24*S.rate; cam0 = S._cam
    def cam(t):
        M, ln = cam0(t); M = np.array(M, float); ln = ln*z
        if aim:      # 只转镜头不挪机位：让主体落在画面指定的位置
            u = UN[aim[0]]; T = S.T0+i/24*S.rate; p = np.array(u.hull(T) if hasattr(u, "hull") else u.pose(T))[:3, 3]+np.array([0, 0, aim[1]]); d = p-M[:3, 3]; tx = 18.0/ln; ty = tx*9/16; a = (aim[2]*2-1)*tx; b = (1-aim[3]*2)*ty; h = math.hypot(d[0], d[1])
            yaw = math.atan2(d[1], d[0])+math.atan(a); pit = math.atan2(d[2], h)-math.atan(b); f = np.array([math.cos(yaw)*math.cos(pit), math.sin(yaw)*math.cos(pit), math.sin(pit)]); r = np.cross(f, [0, 0, 1.0]); r /= np.linalg.norm(r); M[:3, 0], M[:3, 1], M[:3, 2] = r, np.cross(r, f), -f
        from mathutils import Matrix; return Matrix(M.tolist()), ln
    S._cam = cam; return S, k, i, spp, ex
def render(n):
    import stage; S, k, i, spp, _ = setup(n)
    if S.shutter >= 0.2: stage.Air.SPIN = (S.T(i/24), S.shutter/0.045); S.shutter = 0.045
    o = f"{OUT}/{n}"; os.makedirs(o, exist_ok=True); sys.argv = ["stage.py", k, "--w", str(W0), "--spp", str(spp), "--frames", f"[{i}]", "--full", "--out", o]; stage.main()
def comp(n):
    import cv2, fx2, grade; S, k, i, _, ex = setup(n); fx2.CFG["grain"] = 0; import comp as cp; cp.FINE[0] = int(os.environ.get("STILLFINE", "1"))
    for v in fx2.OV_.values(): v.pop("grain", None)
    h = W0*9//16; q = fx2.exr(f"{OUT}/{n}/{i:04d}.exr", True); y, inf = fx2.compose(S, i/24, q, i); y = np.clip(y[..., ::-1]*ex, 0, 1).astype(np.float32); Y = y@np.array([0.0722, 0.7152, 0.2126], np.float32); p = np.percentile(cv2.resize(Y, None, fx=0.25, fy=0.25, interpolation=cv2.INTER_AREA), [1, 99])
    lut, sl = grade.curve(float(p[0]), float(p[1]), **{a: b for a, b in (grade.FIX.get(k) or {}).items() if a != "c"}); Z = np.interp(Y, np.arange(1024)/1023.0, lut).astype(np.float32); z = Z[..., None]+(y-Y[..., None])*float(sl**0.55)
    u = cv2.GaussianBlur(z, (0, 0), 1.1*W0/3840); z = z+(z-u)*0.15; z = z+np.random.RandomState(3).uniform(-0.6, 0.6, z.shape[:2]).astype(np.float32)[..., None]/255      # 轻轻锐一下；加半级抖动，天空不出色带
    o = (np.clip(z, 0, 1)*255+0.5).astype(np.uint8); cv2.imwrite(f"{OUT}/{n}.png", o, [cv2.IMWRITE_PNG_COMPRESSION, 6]); cv2.imwrite(f"{OUT}/{n}_1080.png", cv2.resize(o, (1920, 1080), interpolation=cv2.INTER_AREA), [cv2.IMWRITE_PNG_COMPRESSION, 6]); print("出图", n, o.shape, "体积", inf, flush=True)
if __name__ == "__main__":
    if sys.argv[1] == "list": print("\n".join(f"{n}  {v[0]} 第 {v[1]} 帧" for n, v in L.items())); sys.exit()
    m, N = sys.argv[1], sys.argv[2:]
    for n in N: (render if m == "r" else comp)(n)
