"""微电影场景库：地形 / 天空 / 载具绑定 / 逐帧渲染。
所有动画都写成「时间 → 矩阵」的函数；每帧在快门开、合两个时刻各取一次，写成两个线性关键帧，得到真实的运动模糊。"""
import bpy, numpy as np, math, os, sys, time, json
from mathutils import Matrix, Vector, Euler, Quaternion
sys.path.insert(0, os.path.dirname(__file__)); from nodes import *
F = os.environ["FILM"]; FPS = 24.0; PF = F+"/assets/prefab"; TEX = F+"/assets/ph/tex"; HDR = F+"/assets/ph/hdri"
rad = math.radians
def smooth(x, a=0.0, b=1.0): t = np.clip((np.asarray(x, float)-a)/(b-a), 0, 1); return t*t*(3-2*t)
def lerp(a, b, t): return a+(b-a)*t
def ease(t, d): return float(smooth(t/d))
def key(t, pts):
    """pts=[(时间,值)…] 平滑插值（单调三次），值可以是数或向量"""
    from scipy.interpolate import PchipInterpolator
    x = [p[0] for p in pts]; y = np.array([p[1] for p in pts], float); r = PchipInterpolator(x, y, axis=0, extrapolate=False)(np.clip(t, x[0], x[-1])); return float(r) if np.ndim(r) == 0 else r
def wob(t, seed=0, f=1.0, n=4):
    """平滑随机抖动（-1..1），手持 / 车体用"""
    r = np.random.RandomState(seed); s = 0; a = 0
    for i in range(n): k = 0.6**i; s += k*math.sin(2*math.pi*f*(1.0+1.37*i)*t*(0.8+0.4*r.rand())+r.rand()*6.283); a += k
    return s/a*1.3

# ---------------- 地形 ----------------
_noise = {}
def fbm(x, y, f, octv, seed):
    """二维分形噪声，0..1，均值 0.5（查表 + 三次插值，几百万点也很快）"""
    from scipy.ndimage import map_coordinates, spline_filter
    if seed not in _noise: _noise[seed] = spline_filter(np.random.RandomState(seed).rand(256, 256), order=3, mode="grid-wrap").astype(np.float32)
    g = _noise[seed]; s = 0; a = 0
    for i in range(octv): k = 0.58**i; q = f*2.03**i; s = s+k*map_coordinates(g, [y*q+17.3*i, x*q+5.1*i], order=3, mode="grid-wrap", prefilter=False); a += k
    return 0.5+(s/a-0.5)*1.25
class HF:
    """高度场：Werner 沙丘（周期平铺）+ 小起伏 + 可沿路径压平 / 加坑 / 加凸起"""
    def __init__(s, file="d3b.npy", cell=1.5, amp=0.42, off=(0, 0), rot=0.0, sm=1.3, zmul=1.0, seed=1, rough=1.0):
        from scipy.ndimage import gaussian_filter, spline_filter
        h = np.load(f"{F}/terrain/{file}").astype(np.float64); a = gaussian_filter(h, sm, mode="wrap"); b = gaussian_filter(h, sm*0.55, mode="wrap"); g = np.hypot(*np.gradient(a)); k = smooth(g, 0.5, 1.6); h = a*(1-k)+b*k
        s.c = spline_filter(h*amp*zmul, order=3, mode="grid-wrap"); s.cell = cell; s.off = off; s.cr, s.sr = math.cos(rot), math.sin(rot); s.mods = []; s.rough = rough; s.seed = seed
        r = np.random.RandomState(seed); s.w = [(r.rand()*6.28, r.rand()*6.28, 2*math.pi/L, A) for L, A in ((61, .35), (37, .22), (19, .10), (9.7, .045), (5.3, .02), (2.9, .009))]
    def base(s, x, y):
        from scipy.ndimage import map_coordinates
        X = (x*s.cr-y*s.sr+s.off[0])/s.cell; Y = (x*s.sr+y*s.cr+s.off[1])/s.cell
        h = map_coordinates(s.c, [Y, X], order=3, mode="grid-wrap", prefilter=False)
        for i, (a, p, k, A) in enumerate(s.w): h = h+s.rough*A*np.sin((x*math.cos(a)+y*math.sin(a))*k+p+1.7*np.sin((y*math.cos(a)-x*math.sin(a))*k*0.61+p*2))
        return h
    def __call__(s, x, y, mods=True):
        x = np.asarray(x, float); y = np.asarray(y, float); sh = np.broadcast(x, y).shape; x = np.broadcast_to(x, sh).ravel(); y = np.broadcast_to(y, sh).ravel(); h = s.base(x, y)
        if mods:
            for f in s.mods: h = f(x, y, h)
        return h.reshape(sh)
    def road(s, pts, half=5.0, blend=16.0, sm=14.0, sink=0.0, z=None, fade=14.0):
        """沿路径压出一条平顺的通道"""
        from scipy.ndimage import gaussian_filter1d
        pa = Path(pts, 0.5); P = pa.p; hz = s(P[:, 0], P[:, 1]) if z is None else np.interp(np.arange(len(P))*0.5, *z); hz = gaussian_filter1d(hz, sm/0.5, mode="nearest")-sink; ug = np.arange(len(P))*0.5
        def f(x, y, h):
            u, v, d = pa.project(x, y, half+blend); ok = np.isfinite(d); w = np.zeros(len(x)); w[ok] = (1-smooth(np.abs(v[ok]), half, half+blend))*smooth(u[ok], 0, fade)*smooth(pa.L-u[ok], 0, fade); q = h.copy(); q[ok] = h[ok]*(1-w[ok])+np.interp(u[ok], ug, hz)*w[ok]; return q
        s.mods.append(f)
    def crater(s, cx, cy, r, dep):
        def f(x, y, h): d = np.hypot(x-cx, y-cy)/r; return h-dep*np.maximum(0, 1-(d*1.15)**2)*(d < 0.87)+dep*0.33*np.exp(-((d-1.0)/0.20)**2)*(1+0.3*np.sin(7*np.arctan2(y-cy, x-cx)))
        s.mods.append(f)
    def bump(s, cx, cy, r, hgt):
        s.mods.append(lambda x, y, h: h+hgt*np.exp(-((x-cx)**2+(y-cy)**2)/(2*r*r)))
    def clear(s, cx, y0, z0, y1, z1, half=60.0, m0=3.0, m1=0.8, soft=0.9):
        """长焦视线走廊：把镜头到目标之间挡视线的沙丘压到视线以下（沿 +y 看）"""
        def f(x, y, h):
            t = (y-y0)/(y1-y0); zl = z0+(z1-z0)*t-(m0*(1-t)+m1*t); w = smooth(t, -0.25, -0.05)*(1-smooth(t, 0.955, 0.995))*(1-smooth(np.abs(x-cx), half, half*1.6)); q = (h-zl)/soft; return h-w*soft*np.logaddexp(0, np.clip(q, -30, 60))
        s.mods.append(f)
    def ruts(s, path, u0, u1, dep=0.055, gauge=1.36, half=0.29):
        """已经压好的车辙（几何），带履带板印"""
        def f(x, y, h):
            u, v, d = path.project(x, y, 2.4); ok = np.isfinite(d) & (u > u0) & (u < u1); r = np.abs(np.abs(v)-gauge); b = (1-smooth(r, half, half+0.05))*ok; e = np.exp(-((r-half-0.09)/0.07)**2)*ok; c = smooth(np.sin(u*2*math.pi/0.156), -0.4, 0.5); return h-dep*b*(0.75+0.45*c)+dep*0.55*e
        s.mods.append(f)

def resample(pts, step):
    p = np.asarray(pts, float); from scipy.interpolate import CubicSpline
    if len(p) > 2:
        t = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]); p = CubicSpline(t, p)(np.linspace(0, t[-1], max(50, int(t[-1]/0.25))))
    t = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]); u = np.arange(0, t[-1]+1e-6, step); return np.stack([np.interp(u, t, p[:, k]) for k in range(p.shape[1])], 1)

class Path:
    def __init__(s, pts, step=0.1):
        from scipy.spatial import cKDTree
        s.p = resample(pts, step); s.st = step; s.L = (len(s.p)-1)*step; g = np.gradient(s.p, axis=0); s.a = np.unwrap(np.arctan2(g[:, 1], g[:, 0])); s.kd = cKDTree(s.p)
    def at(s, u):
        i = np.clip(u/s.st, 0, len(s.p)-1.001); k = int(i); f = i-k; p = s.p[k]*(1-f)+s.p[k+1]*f; o = u-np.clip(u, 0, s.L); a = s.a[k]*(1-f)+s.a[k+1]*f; return p+o*np.array([math.cos(a), math.sin(a)]), a
    def project(s, x, y, lim=8.0):
        d, i = s.kd.query(np.stack([x, y], 1), distance_upper_bound=lim); ok = np.isfinite(d); u = np.zeros(len(x)); v = np.full(len(x), 1e3); j = np.minimum(i[ok], len(s.p)-1); q = np.stack([x[ok], y[ok]], 1)-s.p[j]; c, sn = np.cos(s.a[j]), np.sin(s.a[j]); u[ok] = j*s.st+q[:, 0]*c+q[:, 1]*sn; v[ok] = -q[:, 0]*sn+q[:, 1]*c; return u, v, d

TRP = []      # 当前场景里有车辙的路
def terrain(hf, center, az, fov, mat, near=0.5, far=7000, nr=900, na=1500, paths=(), rip_geo=0.0, back=True):
    """以 center 为圆心的极坐标网格：近处厘米级、远处自动变疏，视野外用粗网格补一圈（影子要用）"""
    TRP[:] = list({id(p): p for p in paths}.values())
    def build(a0, a1, na, r, nm, detail):
        A = np.linspace(a0, a1, na); R = np.asarray(r); X = center[0]+R[:, None]*np.cos(A)[None]; Y = center[1]+R[:, None]*np.sin(A)[None]; Z = hf(X, Y); fr = np.ones_like(Z)
        curve = np.maximum(0, R-300)**2/(2*6.4e6); Z = Z-curve[:, None]
        if detail and rip_geo > 0:
            import cv2; d = cv2.imread(f"{TEX}/aerial_beach_01/aerial_beach_01_Displacement_4k.png", cv2.IMREAD_UNCHANGED); d = (d if d.ndim == 2 else d[..., 0]).astype(np.float32); d = (d-d.min())/(d.max()-d.min()); d = cv2.GaussianBlur(d, (0, 0), 2)
            from scipy.ndimage import map_coordinates; N = d.shape[0]; tile = 5.6; w = 1-smooth(R, 8, 26)[:, None]
            # 与材质里的映射一致：旋转 90°，v 朝上
            u = -Y/tile; v = X/tile; dd = map_coordinates(d, [((1-(v % 1))*N) % N, (u % 1)*N], order=1, mode="grid-wrap"); Z = Z+(dd-0.5)*0.05*rip_geo*w; fr = 1-0.7*np.broadcast_to(w, Z.shape)
        nR, nA = Z.shape; co = np.stack([X, Y, Z], -1).astype(np.float32).reshape(-1, 3); i = (np.arange(nR-1)[:, None]*nA+np.arange(nA-1)[None]).ravel(); q = np.stack([i, i+nA, i+nA+1, i+1], 1).astype(np.int32)   # 法线朝上
        me = bpy.data.meshes.new(nm); me.vertices.add(len(co)); me.vertices.foreach_set("co", co.ravel()); me.loops.add(q.size); me.loops.foreach_set("vertex_index", q.ravel()); me.polygons.add(len(q)); me.polygons.foreach_set("loop_start", np.arange(0, q.size, 4, dtype=np.int32)); me.polygons.foreach_set("use_smooth", np.ones(len(q), bool)); me.update(calc_edges=True)
        c64 = co.astype(np.float64); nz = np.stack([fbm(c64[:, 0], c64[:, 1], 0.021, 4, 3), fbm(c64[:, 0], c64[:, 1], 0.33, 4, 5), fbm(c64[:, 0], c64[:, 1], 2.6, 3, 7)], 1); a = me.attributes.new("nz", "FLOAT_VECTOR", "POINT"); a.data.foreach_set("vector", nz.astype(np.float32).ravel())
        wp = np.stack([fbm(c64[:, 0], c64[:, 1], 0.045, 2, 11)-0.5, fbm(c64[:, 0], c64[:, 1], 0.045, 2, 13)-0.5, fr.ravel()/5.0], 1)*5.0; a = me.attributes.new("wp", "FLOAT_VECTOR", "POINT"); a.data.foreach_set("vector", wp.astype(np.float32).ravel())
        if TRP:      # 车辙：每个顶点存最近那条路的（沿路长度、横向偏移、路号）和横向单位向量
            n_ = len(co); tm = np.zeros((n_, 3)); tm[:, 1] = 50; tm[:, 2] = -1; td = np.zeros((n_, 3))
            for k, p in enumerate(TRP):
                u, v, d = p.project(co[:, 0].astype(float), co[:, 1].astype(float), 4.0); ok = np.isfinite(d) & (np.abs(v) < np.abs(tm[:, 1])); an = p.a[np.clip((u/p.st).astype(int), 0, len(p.a)-1)]; tm[ok] = np.stack([u, v, np.full(n_, k)], 1)[ok]; td[ok] = np.stack([-np.sin(an), np.cos(an), 0*an], 1)[ok]
            for nm_, q_ in (("trm", tm), ("trd", td)): a = me.attributes.new(nm_, "FLOAT_VECTOR", "POINT"); a.data.foreach_set("vector", q_.astype(np.float32).ravel())
        o = bpy.data.objects.new(nm, me); bpy.context.scene.collection.objects.link(o); me.materials.append(mat); n = np.empty(3, np.float32); me.polygons[0].normal
        if me.polygons[len(me.polygons)//2].normal.z < 0: me.flip_normals()
        return o
    r = np.concatenate([[0.01], near*np.exp(np.linspace(0, math.log(far/near), nr))]); a = build(az-fov/2, az+fov/2, na, r, "ground", True)
    if back: build(az+fov/2, az-fov/2+2*math.pi, 420, np.concatenate([[0.01], near*np.exp(np.linspace(0, math.log(far/near), 260))]), "ground_back", False)
    return a

# ---------------- 天空 ----------------
def sky(hdri, sun_az, strength=1.0, sun=(1.0, 0.85, 0.68), sun_e=4.0, sun_ang=0.7, clampv=14.0, sun_el=None, tint=(1, 1, 1), gamma=1.0):
    """HDRI 当天空（太阳盘压掉），太阳用同方向的灯：噪点少、影子干净。sun_az 是世界方位角（度，x 轴起逆时针）"""
    import cv2; p = hdri if os.path.exists(hdri) else f"{HDR}/{hdri}.hdr"; a = cv2.imread(p, cv2.IMREAD_ANYDEPTH | cv2.IMREAD_COLOR); a = cv2.resize(a, (1024, 512), interpolation=cv2.INTER_AREA); l = cv2.GaussianBlur(a.mean(-1), (0, 0), 1.5); y, x = np.unravel_index(np.argmax(l[:270]), (270, 1024)); el = 90-(y+0.5)/512*180; th = (0.5-(x+0.5)/1024)*2*math.pi
    w = bpy.data.worlds.new("W"); bpy.context.scene.world = w; w.use_nodes = True; T = NT(w.node_tree); T.t.nodes.clear(); out = T.n("ShaderNodeOutputWorld"); bg = T.n("ShaderNodeBackground"); T.L(bg.outputs[0], out.inputs[0]); mp = T.n("ShaderNodeMapping"); T.L(T.n("ShaderNodeTexCoord").outputs["Generated"], mp.inputs[0]); mp.inputs["Rotation"].default_value = (0, 0, th-rad(sun_az))
    e = T.n("ShaderNodeTexEnvironment"); e.image = bpy.data.images.load(p); T.L(mp.outputs[0], e.inputs[0]); c = T.mix(1.0, e.outputs[0], (clampv,)*3, "DARKEN"); c = T.mix(1.0, c, tint, "MULTIPLY"); T.L(c, bg.inputs[0]); bg.inputs[1].default_value = strength; w.cycles.sampling_method = "NONE"
    E = el if sun_el is None else sun_el; d = np.array([math.cos(rad(E))*math.cos(rad(sun_az)), math.cos(rad(E))*math.sin(rad(sun_az)), math.sin(rad(E))])
    L = bpy.data.lights.new("Sun", "SUN"); L.energy = sun_e; L.color = sun; L.angle = rad(sun_ang); o = bpy.data.objects.new("Sun", L); o.rotation_euler = Vector(d).to_track_quat("Z", "Y").to_euler(); bpy.context.scene.collection.objects.link(o); print("SKY", os.path.basename(p), "sun el", round(el, 1), "use", round(E, 1)); return d

# ---------------- 载具 ----------------
_lib = {}
def append(name):
    """从 prefab 读入，返回 {名字: 对象}（网格共享）"""
    if name not in _lib:
        with bpy.data.libraries.load(f"{PF}/{name}.blend") as (a, b): b.objects = list(a.objects)
        _lib[name] = {o.name.split(".")[0]: o for o in b.objects}
    r = {}
    for k, o in _lib[name].items(): c = o.copy(); bpy.context.scene.collection.objects.link(c); r[k] = c
    return r
def T3(x, y, z): return Matrix.Translation((x, y, z))
def Rx(a): return Matrix.Rotation(a, 4, "X")
def Ry(a): return Matrix.Rotation(a, 4, "Y")
def Rz(a): return Matrix.Rotation(a, 4, "Z")

class Tank99:
    """99A：drive(t)->沿路径长度；turret(t)、gun(t) 角度（弧度）；会按地形起伏、前后俯仰、逐节走履带"""
    TUR = Vector((0, 0.191, 1.55)); GUN = Vector((0, 1.491, 1.80)); HY = 1.95
    def __init__(s, num, path, drive, hf, turret=lambda t: 0.0, gun=lambda t: 0.0, recoil=lambda t: 0.0, kick=lambda t: 0.0, track_off=None, seed=0, lift=0.0, sink=0.03):
        p = append("99a"); s.num = num; s.o = {}; s.path = path; s.drive = drive; s.hf = hf; s.turret = turret; s.gun = gun; s.recoil = recoil; s.kick = kick; s.seed = seed; s.track_off = track_off; s.sink = sink
        for k, o in p.items():
            if k.startswith("turret") and k != "turret"+num: bpy.data.objects.remove(o); continue
            s.o["turret" if k.startswith("turret") else k] = o
        z = np.load(PF+"/99a_track.npz"); s.tr = {}
        for sd in ("L", "R"):
            o = s.o["track"+sd]; o.data = o.data.copy(); s.tr[sd] = {k: z[k+sd] for k in ("x", "loc", "s", "loop", "ang", "len")}; o.shape_key_add(name="a"); o.shape_key_add(name="b"); s.tr[sd]["n"] = len(o.data.vertices)
        s.w = {k: (Vector(o.location), o.get("r", 0.36)) for k, o in s.o.items() if k[0] == "w" and k[1:].isdigit()}; s.ant = {k: Vector(s.o[k].location) for k in ("antL", "antR")}; s._hc = {}
    def ground(s, t):
        k = round(t, 4)
        if k in s._hc: return s._hc[k]
        u = s.drive(t); (x, y), a = s.path.at(u); c, sn = math.cos(a), math.sin(a); ys = np.array([-2.0, -1.0, 0, 1.0, 2.0, 3.0]); X = []; Y = []
        for sx in (-1.37, 1.37): X.append(x+ys*c+sx*sn); Y.append(y+ys*sn-sx*c)
        h = s.hf(np.array(X), np.array(Y)); A = np.stack([np.ones(12), np.tile(ys, 2), np.repeat([-1.37, 1.37], 6)], 1); q, *_ = np.linalg.lstsq(A, h.ravel(), rcond=None); s._hc[k] = (x, y, a, q[0], q[1], q[2]); return s._hc[k]
    def hull(s, t):
        """车体矩阵：地形（带一点延迟的弹簧平滑）+ 加减速点头 + 路面颠簸"""
        G = [s.ground(t-d) for d in (0, 0.06, 0.12, 0.18, 0.24)]; w = np.array([0.32, 0.27, 0.2, 0.13, 0.08]); g = np.array([q[3:] for q in G]); z0, py, rx = (g*w[:, None]).sum(0); z0 = G[0][3]*0.6+z0*0.4
        v = (s.drive(t+0.02)-s.drive(t-0.02))/0.04; ac = (s.drive(t+0.15)-2*s.drive(t)+s.drive(t-0.15))/0.0225; f = min(1.0, abs(v)/8)
        pitch = math.atan(py)+rad(-np.clip(-ac*0.35, -2.2, 2.2))+rad(0.55*f*wob(t, s.seed+1, 1.3))+s.kick(t); roll = math.atan(rx)+rad(0.45*f*wob(t, s.seed+2, 1.1)); z = z0+0.02*f*wob(t, s.seed+3, 1.7)-s.sink; x, y, a = G[0][:3]
        return T3(x, y, z) @ Rz(a-math.pi/2) @ T3(0, 0, 0.55) @ Rx(pitch) @ Ry(-roll) @ T3(0, 0, -0.55), v
    def pose(s, t):
        M, v = s.hull(t); u = s.drive(t); r = {"hull": M}; Tm = M @ T3(*s.TUR) @ Rz(s.turret(t)); r["turret"] = Tm; r["gun"] = Tm @ T3(*(s.GUN-s.TUR)) @ Rx(s.gun(t)) @ T3(0, -s.recoil(t), 0); f = min(1, abs(v)/8)
        for k, (c, rr) in s.w.items(): bob = 0.012*f*math.sin(u*2.1+c.y*1.7+c.x) if int(k[1:]) <= 12 else 0; r[k] = M @ T3(c.x, c.y, c.z+bob) @ Rx(-u/rr)
        for i, (k, c) in enumerate(s.ant.items()): r[k] = Tm @ T3(*c) @ Rx(rad(-3-7*f+4*f*wob(t, s.seed+9+i, 2.3))) @ Ry(rad(3*f*wob(t, s.seed+19+i, 2.0))) @ Matrix.Diagonal((1.7, 1.7, 1, 1))     # 天线加粗一点，不然细得采样不到
        r["trackL"] = r["trackR"] = M; return r
    def deform(s, t0, t1):
        for sd in ("L", "R"):
            d = s.tr[sd]; o = s.o["track"+sd]
            if s.track_off == sd: continue
            kb = o.data.shape_keys.key_blocks; L = float(d["len"])
            for nm, t in (("a", t0), ("b", t1)):
                q = (d["s"]+s.drive(t)) % L; i = q/L*2000; k = np.minimum(i.astype(int), 1999); f = (i-k)[:, None]; p = d["loop"][k]*(1-f)+d["loop"][k+1]*f; a = d["ang"][k]*(1-f[:, 0])+d["ang"][k+1]*f[:, 0]; c, sn = np.cos(a), np.sin(a); l = d["loc"]; co = np.stack([d["x"], p[:, 0]+l[:, 0]*c-l[:, 1]*sn, p[:, 1]+l[:, 0]*sn+l[:, 1]*c], 1).astype(np.float32); kb[nm].data.foreach_set("co", co.ravel())
                if nm == "a": kb[0].data.foreach_set("co", co.ravel()) if kb[0].name != "a" else None
            o.data.update()
    def muzzle(s, t): return s.pose(t)["gun"] @ Vector((0, 5.53, 0.02))
    def break_track(s, sd, sx=1.0):
        """断开的履带：下半段压在负重轮下，上半段搭在托带轮上，断头垂到车头前的沙地上"""
        d = s.tr[sd]; P = [(4.35, 0.05, 0.35), (3.9, 0.035, 0.16), (3.2, 0.03, 0.03), (2.2, 0.03, 0), (0, 0.03, 0), (-2.0, 0.03, 0), (-2.7, 0.12, 0), (-3.25, 0.42, 0), (-3.48, 0.75, 0), (-3.25, 1.05, 0), (-2.7, 1.10, 0), (-1.2, 1.0, 0), (0.4, 0.98, 0), (1.9, 1.0, 0), (2.9, 0.98, 0), (3.38, 0.82, 0.02), (3.62, 0.45, 0.06), (3.85, 0.13, 0.14), (4.35, 0.06, 0.30), (5.1, 0.05, 0.62), (5.7, 0.06, 1.05), (6.0, 0.06, 1.5)]
        q = resample(P, 0.01); t = np.arange(len(q))*0.01; s0 = d["s"]*(t[-1]/float(d["len"])); y = np.interp(s0, t, q[:, 0]); z = np.interp(s0, t, q[:, 1]); xo = np.interp(s0, t, q[:, 2]); g = np.gradient(q, axis=0); a = np.interp(s0, t, np.unwrap(np.arctan2(g[:, 1], g[:, 0]))); a0 = float(d["ang"][np.argmin(np.abs(d["loop"][:, 1]-d["loop"][:, 1].min()))]); r = np.random.RandomState(4); a = a-math.pi+(a0 if abs(a0) < 1 else a0-math.pi*round(a0/math.pi)); l = d["loc"]; c, sn = np.cos(a), np.sin(a)
        co = np.stack([d["x"]+xo*sx, y+l[:, 0]*c-l[:, 1]*sn, z+l[:, 0]*sn+l[:, 1]*c+0.02], 1).astype(np.float32); o = s.o["track"+sd]; o.shape_key_clear(); o.data.vertices.foreach_set("co", co.ravel()); o.data.update(); s.track_off = sd

class Rigid:
    """静态分组的载具 / 道具：fn(t) -> {部件: 矩阵}"""
    def __init__(s, name, fn, only=None, hide=()):
        s.o = {k: o for k, o in append(name).items()}; s.fn = fn
        for k in list(s.o):
            if (only and k not in only) or k in hide: bpy.data.objects.remove(s.o.pop(k))
    def pose(s, t): return s.fn(t)
    def deform(s, a, b): pass

def charred(rig, keep=()):
    """烧毁后的样子：发黑、铁锈、白灰"""
    m = bpy.data.materials.get("charred")
    if m is None: m = bpy.data.materials.new("charred"); paint(m, base_rgb=(0.028, 0.022, 0.018), rough=0.92, dust=0.35, wear=0.25, bevel=0, grime=1.0, spec=0.1)
    for k, o in rig.o.items():
        if k in keep: continue
        o.data = o.data.copy(); [o.data.materials.__setitem__(i, m) for i in range(len(o.data.materials))]
    return rig
HIDE = T3(0, 0, -900)
def crest(hf, x, y0, y1): y = np.linspace(y0, y1, 600); return float(y[np.argmax(hf(np.full(600, x), y))])
def drive_const(v, u0=0.0): return lambda t: u0+v*t
def drive_key(pts):
    """速度关键帧 [(t,v)…] 积分成路程"""
    T = np.linspace(-1.0, 12, 5200); v = np.array([key(q, pts) for q in T]); S = np.concatenate([[0], np.cumsum((v[1:]+v[:-1])/2*np.diff(T))]); S -= np.interp(0, T, S); return lambda t: float(np.interp(t, T, S))

def t90(path, drive, hf, turret=lambda t: 0.0, gun=lambda t: 0.0, seed=0, recoil=lambda t: 0.0):
    class Q: pass
    g = Tank99.ground; h = Tank99.hull; q = Q(); q.path = path; q.drive = drive; q.hf = hf; q._hc = {}; q.seed = seed; q.kick = lambda t: 0.0; q.sink = 0.03; q.ground = lambda t: g(q, t)
    def fn(t): M, v = h(q, t); Tm = M @ T3(0.007, -0.1225, 1.529) @ Rz(turret(t)); return {"hull": M, "turret": Tm, "gun": Tm @ T3(-0.0406, 0.8265, 0.456) @ Rx(gun(t)) @ T3(0, -recoil(t), 0)}
    r = Rigid("t90m", fn); r.path = path; r.drive = drive; r.hf = hf; r.muzzle = lambda t: fn(t)["gun"] @ Vector((0, 5.0, 0)); r.hullM = lambda t: h(q, t)[0]; return r

def j20(fn, bay=lambda t: 0.0):
    def f(t): M = fn(t); b = bay(t); return {"body": M, "canopy": M, "bayL": M @ T3(-0.78, 0, 1.30) @ Ry(b*rad(85)), "bayR": M @ T3(0.78, 0, 1.30) @ Ry(-b*rad(85))}
    return Rigid("j20", f)
def heli(key, fn, rpm=330):
    r, tr = {"z10": ((-0.02, 1.15, 3.6), (0.58, -6.62, 3.0)), "z21": ((0, 3.05, 3.6), (0.4, -6.42, 3.6))}[key]; w = rpm/60*2*math.pi
    def f(t): M = fn(t); return {"body": M, "rotor": M @ T3(*r) @ Rz(w*t), "trotor": M @ T3(*tr) @ Rx(w*4.6*t)}
    return Rigid(key, f)

# ---------------- 相机 / 灯 / 渲染 ----------------
def look(p, t, roll=0.0):
    p = Vector(p); d = (Vector(t)-p); q = d.to_track_quat("-Z", "Y"); return T3(*p) @ q.to_matrix().to_4x4() @ Rz(roll)
class Shot:
    def __init__(s, name, dur, cam, lens=35, fstop=None, focus=None, sensor=36.0, exposure=0.0):
        s.name = name; s.dur = dur; s.cam = cam; s.rigs = []; s.lens = lens; s.fstop = fstop; s.focus = focus; s.pre = []; s.exposure = exposure; s.sensor = sensor; s.meta = {}; s.lights = []
    def add(s, *r): s.rigs += r; return r[0] if len(r) == 1 else r
    def light(s, fn, radius=0.5, color=(1, 0.55, 0.22)):
        """fn(t)->(位置, 功率W)；炮口焰、爆炸照亮周围"""
        L = bpy.data.lights.new("P", "POINT"); L.shadow_soft_size = radius; L.color = color; o = bpy.data.objects.new("P", L); bpy.context.scene.collection.objects.link(o); s.lights.append((o, fn))
def new(): bpy.ops.wm.read_factory_settings(use_empty=True); _lib.clear(); bpy.context.preferences.edit.keyframe_new_interpolation_type = "LINEAR"
def props(name, off=(0, 0)):
    """Poly Haven 模型（石头、灌木）：返回对象列表"""
    p = f"{F}/assets/ph/model/{name}/{name}.blend"
    with bpy.data.libraries.load(p) as (a, b): b.objects = [o for o in a.objects]
    # 这些模型都带着「加权法线」修改器：带修改器的物体每复制一份就各算一份网格（一百多丛灌木能吃掉 8 GB）。先算好存成普通网格，复制出来的才真正共用
    ob = [o for o in b.objects if o and o.type == "MESH"]; col = bpy.context.scene.collection.objects; mo = [o for o in ob if len(o.modifiers)]
    for o in mo: col.link(o)
    dg = bpy.context.evaluated_depsgraph_get(); dg.update(); me = {o.name: bpy.data.meshes.new_from_object(o.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg) for o in mo}
    for o in mo: o.modifiers.clear(); o.data = me[o.name]; col.unlink(o)
    return ob
def scatter(objs, pts, hf, smin=0.6, smax=1.5, seed=0, sink=0.03, tint=True):
    r = np.random.RandomState(seed); out = []
    for i, (x, y) in enumerate(pts):
        o = objs[r.randint(len(objs))]; c = o.copy(); k = r.uniform(smin, smax); z = float(hf(x, y)); c.matrix_world = T3(x, y, z-sink*k) @ Rz(r.rand()*6.28) @ Matrix.Scale(k, 4); bpy.context.scene.collection.objects.link(c); out.append(c)
    return out

def setup(w, h, spp, bounces=3, shutter=0.5, clamp=8.0, vol=False):
    sc = bpy.context.scene; r = sc.render; r.engine = "CYCLES"; c = sc.cycles; c.device = "CPU"; c.samples = spp; c.use_adaptive_sampling = False; c.max_bounces = bounces; c.diffuse_bounces = min(2, bounces); c.glossy_bounces = 2; c.transmission_bounces = 4; c.transparent_max_bounces = 16; c.caustics_reflective = c.caustics_refractive = False; c.sample_clamp_indirect = clamp; c.sample_clamp_direct = 60
    c.use_light_tree = False; c.use_denoising = True; c.denoiser = "OPENIMAGEDENOISE"; c.denoising_input_passes = "RGB_ALBEDO_NORMAL"; c.denoising_prefilter = "FAST"; c.denoising_quality = "HIGH"; c.sampling_pattern = "BLUE_NOISE" if "BLUE_NOISE" in [e.identifier for e in c.bl_rna.properties["sampling_pattern"].enum_items] else c.sampling_pattern
    r.use_persistent_data = True; r.resolution_x, r.resolution_y = w, h; r.resolution_percentage = 100; r.use_motion_blur = shutter > 0; r.motion_blur_shutter = shutter; r.film_transparent = False; c.filter_width = 1.3; r.threads_mode = "AUTO"
    sc.view_settings.view_transform = "Raw" if "Raw" in [i.identifier for i in sc.view_settings.bl_rna.properties["view_transform"].enum_items] else "Standard"; vl = sc.view_layers[0]; vl.use_pass_mist = True; vl.cycles.denoising_store_passes = False
    r.use_file_extension = True; im = r.image_settings
    try: im.media_type = "MULTI_LAYER_IMAGE"
    except Exception: pass
    im.file_format = "OPEN_EXR_MULTILAYER"; im.color_depth = "16"; im.exr_codec = "DWAA"
MIST = 12000.0      # 和 comp.MF 一致
def render(shot, out, w=1920, h=804, spp=12, frames=None, shutter=0.5, bounces=3, meta_only=False):
    sc = bpy.context.scene; setup(w, h, spp, bounces, shutter); os.makedirs(out, exist_ok=True); W = bpy.context.scene.world; W.mist_settings.start = 0; W.mist_settings.depth = MIST; W.mist_settings.falloff = "LINEAR"
    cd = bpy.data.cameras.new("Cam"); cam = bpy.data.objects.new("Cam", cd); sc.collection.objects.link(cam); sc.camera = cam; cd.sensor_width = shot.sensor; cd.clip_start = 0.02; cd.clip_end = 20000; N = int(round(shot.dur*FPS)); fr = 10; sc.frame_start = 1; sc.frame_end = 20
    def setkeys(o, m0, m1):
        if o.rotation_mode != "QUATERNION": o.rotation_mode = "QUATERNION"
        o.animation_data_clear(); l0, q0, s0 = m0.decompose(); l1, q1, s1 = m1.decompose()
        if q0.dot(q1) < 0: q1 = -q1
        o.scale = s0
        if shutter <= 0 or ((l1-l0).length < 1e-5 and abs(q0.dot(q1)) > 1-1e-10): o.location = l0; o.rotation_quaternion = q0; return
        for f, l, q in ((fr-shutter/2, l0, q0), (fr+shutter/2, l1, q1)): o.location = l; o.rotation_quaternion = q; o.keyframe_insert("location", frame=f); o.keyframe_insert("rotation_quaternion", frame=f)
    import nodes; nodes.cheapen(); fl = frames if frames is not None else range(N); meta = {}; R_ = [r for r in shot.rigs if getattr(r, "path", None) is not None]; geo = {}
    for k, r in enumerate(R_):      # 合成要用：路径 + 路边地面高度（扬尘沿着路走、贴着地形）
        P = r.path; U = np.arange(0, P.L+1.0, 1.0); V = np.arange(-14, 14.1, 2.0); q = np.array([P.at(u)[0] for u in U]); a = np.array([P.at(u)[1] for u in U]); geo[f"z{k}"] = r.hf(q[:, :1]-np.sin(a)[:, None]*V, q[:, 1:]+np.cos(a)[:, None]*V).astype(np.float32); geo[f"p{k}"] = P.p[::5].astype(np.float32); geo[f"a{k}"] = P.a[::5].astype(np.float32)
    if geo: np.savez(f"{out}/geo.npz", **geo)
    mp = f"{out}/meta.json"; meta = json.load(open(mp)) if os.path.exists(mp) else {}
    for i in fl:
        p = f"{out}/{i:04d}.exr"; t = i/FPS; t0 = t-shutter/2/FPS; t1 = t+shutter/2/FPS; tic = time.time()
        C = shot.cam(t); ln = shot.lens(t) if callable(shot.lens) else shot.lens; tx = shot.sensor/2/ln; m = {"cam": [list(q) for q in C], "lens": ln, "tanx": tx, "tany": tx*h/w, "t": t}
        if shot.fstop: m["fstop"] = shot.fstop(t) if callable(shot.fstop) else shot.fstop; m["focus"] = float(shot.focus(t) if callable(shot.focus) else shot.focus)
        for k, f in shot.meta.items(): m[k] = np.asarray(f(t)).tolist()
        for k, r in enumerate(R_): M = r.hull(t)[0] if isinstance(r, Tank99) else r.fn(t)["hull"]; m[f"rig{k}"] = {"u": float(r.drive(t)), "v": float((r.drive(t+0.02)-r.drive(t-0.02))/0.04), "hull": np.array(M).tolist()}
        meta[str(i)] = m
        if meta_only: continue
        if os.path.exists(p) and os.path.getsize(p) > 1000: continue
        for f in shot.pre: f(t)
        setkeys(cam, shot.cam(t0), shot.cam(t1)); cd.lens = ln
        if shot.fstop: cd.dof.use_dof = True; cd.dof.aperture_fstop = shot.fstop(t) if callable(shot.fstop) else shot.fstop; cd.dof.focus_distance = shot.focus(t) if callable(shot.focus) else shot.focus; cd.dof.aperture_blades = 7
        for r in shot.rigs:
            a = r.pose(t0); b = r.pose(t1)
            for k, o in r.o.items(): setkeys(o, a[k], b[k])
            r.deform(t0, t1)
            if isinstance(r, Tank99):
                for sd in ("L", "R"):
                    if r.track_off == sd: continue
                    sk = r.o["track"+sd].data.shape_keys; sk.animation_data_clear(); kb = sk.key_blocks["b"]
                    for f, v in ((fr-shutter/2, 0.0), (fr+shutter/2, 1.0)): kb.value = v; kb.keyframe_insert("value", frame=f)
        for o, f in shot.lights: q, e = f(t); o.location = q; o.data.energy = e; o.hide_render = e <= 0
        sg = bpy.data.materials.get("sand"); px = sg and sg.node_tree.nodes.get("PXM")
        if px: px.outputs[0].default_value = 2*tx/w
        for k, P in enumerate(TRP):      # 车辙露到车开过的最远处；倒车时前面留着刚压的印子
            nd = sg.node_tree.nodes.get(f"TRAIL{k}"); v = -1e6
            for r in shot.rigs:
                if getattr(r, "path", None) is P and hasattr(r, "drive"): dm = max(r.drive(t-q) for q in np.linspace(0, 3, 31)); v = max(v, dm+2.2 if r.drive(t) < dm-0.3 else dm-2.0)
            if nd: nd.outputs[0].default_value = v
        sc.cycles.seed = i*7+1; sc.frame_set(fr); r = sc.render; r.filepath = p[:-4]; r.use_overwrite = True; t2 = time.time(); bpy.ops.render.render(write_still=True); print(f"FR {shot.name} {i}/{N} prep {t2-tic:.1f} render {time.time()-t2:.1f}", flush=True)
        json.dump(meta, open(mp+".tmp", "w")); os.replace(mp+".tmp", mp)
    json.dump(meta, open(mp+".tmp", "w")); os.replace(mp+".tmp", mp)
