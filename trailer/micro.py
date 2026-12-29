"""一镜到底 · 前半段：镜头贴着一辆 99A，从车尾散热格栅滑到炮口外侧，中间不接。24 秒（36 拍）。
灯跟着镜头走，每四拍扫一遍；两遍之间最暗的那一下，浮沙换成雨水、再换成积雪。
python micro.py test 输出.jpg 时刻…    python micro.py r [帧表达式]"""
import sys; from look import *; from mathutils import Quaternion; from scipy.interpolate import PchipInterpolator, CubicSpline
BT = 2/3; DUR = 36*BT; N = int(round(DUR*24)); AM, BL, WM = (1.0, 0.56, 0.26), (0.46, 0.68, 1.0), (1.0, 0.82, 0.62)
def ss(x, a=0., b=1.): t = min(max((x-a)/(b-a), 0), 1); return t*t*(3-2*t)
def wob(t, s, f=1.0): r = np.random.RandomState(s); return sum(0.6**i*math.sin(2*math.pi*f*(1+1.37*i)*t*(0.8+0.4*r.rand())+r.rand()*6.283) for i in range(4))/2.0
K = [   # 秒, 机位, 看哪, 焦距, 侧倾°
 (0.0,  (1.02, -3.42, 1.80), (0.52, -2.98, 1.58), 48, -4),      # 车尾格栅
 (2.7,  (1.05, -2.45, 1.80), (0.62, -1.88, 1.60), 46, -2),      # 百叶窗
 (5.3,  (1.92, -1.55, 1.84), (1.50, -0.90, 1.60), 42, 3),       # 拖缆顺着侧裙走
 (8.0,  (2.02, -0.52, 2.26), (1.26, -0.05, 2.12), 42, 2),       # 炮塔侧面挂篮、油桶
 (10.7, (1.40, 0.02, 2.62), (0.86, 0.60, 2.34), 44, -3),        # 炮塔顶
 (13.3, (0.22, 1.42, 2.62), (-0.44, 0.76, 2.42), 46, -2),       # 炮长镜玻璃、雨刮
 (16.0, (0.92, 2.38, 2.40), (0.56, 1.56, 2.06), 44, 2),         # 炮塔正面、吊环
 (18.4, (0.66, 2.75, 2.10), (0.02, 3.35, 1.82), 40, 3),         # 炮管根
 (21.4, (0.50, 5.00, 2.02), (0.0, 5.95, 1.82), 36, 0),          # 顺着炮管往前
 (24.0, (0.46, 6.45, 1.97), (0.0, 7.75, 1.80), 32, 0)]          # 炮口外侧，朝着射击方向
T_ = np.array([k[0] for k in K]); fp = CubicSpline(T_, np.array([k[1] for k in K]), bc_type="natural"); fg = CubicSpline(T_, np.array([k[2] for k in K]), bc_type="natural"); fl = PchipInterpolator(T_, [k[3] for k in K]); fr = PchipInterpolator(T_, [k[4] for k in K])
SW = 4*BT      # 灯扫一遍多久
def sweep(t):
    k = (t/SW) % 1; return k, (math.sin(math.pi*k)**0.8)
def env(t):
    """这一遍是什么气候"""
    i = int(t/SW); return (dict(dust=.85), dict(dust=.85), dict(dust=.7), dict(wet=1.0), dict(wet=1.0), dict(wet=.95), dict(snow=1.0), dict(snow=.9), dict(dust=.75), dict(dust=.75))[min(i, 9)]
class Mic:
    def __init__(s):
        s.o, s.j = append("ztz99a2"); s.obs = list(s.o.values()); s.last = None; s.l = area("key", (0, 0, 3), (0, 0, 0), 0.26, 60, AM, 0.75); s.r = area("rim", (0, 0, 3), (0, 0, 0), 0.40, 20, BL, 0.5); s.cam = cam((0, 0, 3), (0, 0, 0), 45, 2.2, 1.0); s.mv = [s.l, s.r, s.cam]
    def pose(s, t):
        e = env(t); i = int(t/SW)
        if s.last != i: props(s.obs, **e); [(o.update_tag(), None) for o in s.obs]; s.last = i
        P, g = fp(min(max(t, 0), DUR)), fg(min(max(t, 0), DUR)); h = 0.0016; P = P+np.array([wob(t*5, 1), wob(t*5, 2), wob(t*5, 3)])*h+np.array([wob(t, 4, .5), wob(t, 5, .5), wob(t, 6, .5)])*0.010; s.cam.location = P; s.cam.rotation_quaternion = (Vector(P)-Vector(g)).to_track_quat("Z", "Y") @ Quaternion((0, 0, 1), math.radians(float(fr(min(max(t, 0), DUR))))); s.cam.data.lens = float(fl(min(max(t, 0), DUR))); D = float(np.linalg.norm(P-g)); s.cam.data.dof.focus_distance = D
        k, w = sweep(t); d = g-P; d /= np.linalg.norm(d); rt = np.cross(d, [0, 0, 1.0]); rt /= np.linalg.norm(rt); cold = "wet" in e or "snow" in e; sg = 1 if i % 2 == 0 else -1; L = g+rt*sg*(1.7-3.4*k)+d*0.55+np.array([0, 0, 0.72]); s.l.location = L; s.l.rotation_euler = Vector(L-g).to_track_quat("Z", "Y").to_euler(); s.l.data.color = BL if cold else AM; pw = 62*(D/0.75)**1.2*(0.55 if "snow" in e else 1.25 if "wet" in e else 1.0); s.l.data.energy = pw*(0.02+0.98*w)*ss(t, 0.0, 1.0); R = g-rt*sg*1.0-d*0.1+np.array([0, 0, 0.85])+d*0.9; s.r.location = R; s.r.rotation_euler = Vector(R-g).to_track_quat("Z", "Y").to_euler(); s.r.data.color = AM if cold else BL; s.r.data.energy = 13*(D/0.75)**1.2*(0.06+0.94*w)*ss(t, 0.3, 1.5)*(0.6 if "snow" in e else 1)
def build(w, spp): sc = reset(w, int(round(w*0.41875/2))*2, spp, 3, 0.025); world((0.0016, 0.0020, 0.0032), 1.0); return sc, Mic()
def keyed(sc, s, t, fr_=10, sh=0.5):
    for o in s.mv: o.animation_data_clear()
    for f, u in ((fr_-sh/2, t-sh/48), (fr_+sh/2, t+sh/48)):
        s.pose(u if int(max(u, 0)/SW) == int(t/SW) else t)
        for o in s.mv: o.keyframe_insert("location", frame=f); o.keyframe_insert("rotation_quaternion" if o.rotation_mode == "QUATERNION" else "rotation_euler", frame=f)
    s.pose(t); sc.render.use_motion_blur = True; sc.render.motion_blur_shutter = sh; sc.frame_set(fr_)
if __name__ == "__main__":
    if sys.argv[1] == "test":
        import cv2; w = int(os.environ.get("TW", "480")); sc, s = build(w, int(os.environ.get("TS", "8"))); im = []
        for a in sys.argv[3:]: s.pose(float(a)); p = f"{S_}/test/mc.exr"; shoot(sc, p); q = (aces(rexr(p)["C"])[..., ::-1]**(1/2.2)*255).astype(np.uint8).copy(); cv2.putText(q, a, (6, 18), 0, .5, (255, 255, 255), 1, cv2.LINE_AA); im.append(q)
        while len(im) % 3: im.append(np.zeros_like(im[0]))
        cv2.imwrite(sys.argv[2], np.vstack([np.hstack(im[i:i+3]) for i in range(0, len(im), 3)]), [1, 92])
    else:
        d = f"{S_}/take/m"; os.makedirs(d, exist_ok=True); sc, s = build(1536, 12); sc.view_layers[0].use_pass_z = True; r = sc.render.image_settings; r.media_type = "MULTI_LAYER_IMAGE"; r.color_depth = "16"
        for i in (eval(sys.argv[2]) if len(sys.argv) > 2 else range(N)):
            p = f"{d}/{i:04d}.exr"
            if os.path.exists(p): continue
            keyed(sc, s, i/24); sc.cycles.seed = i; sc.render.filepath = p+".tmp.exr"; t0 = time.time(); bpy.ops.render.render(write_still=True); os.replace(p+".tmp.exr", p); print("渲 m", i, N, round(time.time()-t0, 1), flush=True)
