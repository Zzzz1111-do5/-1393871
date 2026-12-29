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
    "直10编队": ("s30", 50, 1.42, 0.22, ("Z1", 2.0, 0.76, 0.58), 24, 1.0),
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
def setup(n):
    """把镜头改成单张用的样子"""
    import shots2; from battle import UN; k, i, z, sh, aim, spp, ex = L[n]; spp = int(os.environ.get("STILLSPP", spp)); S = shots2.SH[k]; S.hgt = 1080; S.shutter = sh; cam0 = S._cam
    def cam(t):
        M, ln = cam0(t); M = np.array(M, float); ln = ln*z
        if aim:      # 只转镜头不挪机位：让主体落在画面指定的位置
            u = UN[aim[0]]; T = S.T0+i/24*S.rate; p = np.array(u.hull(T) if hasattr(u, "hull") else u.pose(T))[:3, 3]+np.array([0, 0, aim[1]]); d = p-M[:3, 3]; tx = 18.0/ln; ty = tx*9/16; a = (aim[2]*2-1)*tx; b = (1-aim[3]*2)*ty; h = math.hypot(d[0], d[1])
            yaw = math.atan2(d[1], d[0])+math.atan(a); pit = math.atan2(d[2], h)-math.atan(b); f = np.array([math.cos(yaw)*math.cos(pit), math.sin(yaw)*math.cos(pit), math.sin(pit)]); r = np.cross(f, [0, 0, 1.0]); r /= np.linalg.norm(r); M[:3, 0], M[:3, 1], M[:3, 2] = r, np.cross(r, f), -f
        from mathutils import Matrix; return Matrix(M.tolist()), ln
    S._cam = cam; return S, k, i, spp, ex
def render(n):
    import stage; S, k, i, spp, _ = setup(n); o = f"{OUT}/{n}"; os.makedirs(o, exist_ok=True); sys.argv = ["stage.py", k, "--w", str(W0), "--spp", str(spp), "--frames", f"[{i}]", "--full", "--out", o]; stage.main()
def comp(n):
    import cv2, fx2, grade; S, k, i, _, ex = setup(n); fx2.CFG["grain"] = 0
    for v in fx2.OV_.values(): v.pop("grain", None)
    h = W0*9//16; q = fx2.base(S, f"{OUT}/{n}", i, W0, h); y, inf = fx2.compose(S, i/24, q, i); y = np.clip(y[..., ::-1]*ex, 0, 1).astype(np.float32); Y = y@np.array([0.0722, 0.7152, 0.2126], np.float32); p = np.percentile(cv2.resize(Y, None, fx=0.25, fy=0.25, interpolation=cv2.INTER_AREA), [1, 99])
    lut, sl = grade.curve(float(p[0]), float(p[1]), **{a: b for a, b in (grade.FIX.get(k) or {}).items() if a != "c"}); Z = np.interp(Y, np.arange(1024)/1023.0, lut).astype(np.float32); z = Z[..., None]+(y-Y[..., None])*float(sl**0.55)
    u = cv2.GaussianBlur(z, (0, 0), 1.6*W0/3840); z = z+(z-u)*0.35; z = z+np.random.RandomState(3).uniform(-0.6, 0.6, z.shape[:2]).astype(np.float32)[..., None]/255      # 轻轻锐一下；加半级抖动，天空不出色带
    o = (np.clip(z, 0, 1)*255+0.5).astype(np.uint8); cv2.imwrite(f"{OUT}/{n}.png", o, [cv2.IMWRITE_PNG_COMPRESSION, 6]); cv2.imwrite(f"{OUT}/{n}_1080.png", cv2.resize(o, (1920, 1080), interpolation=cv2.INTER_AREA), [cv2.IMWRITE_PNG_COMPRESSION, 6]); print("出图", n, o.shape, "体积", inf, flush=True)
if __name__ == "__main__":
    if sys.argv[1] == "list": print("\n".join(f"{n}  {v[0]} 第 {v[1]} 帧" for n, v in L.items())); sys.exit()
    m, N = sys.argv[1], sys.argv[2:]
    for n in N: (render if m == "r" else comp)(n)
