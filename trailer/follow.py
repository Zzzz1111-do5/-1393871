"""跟着炮弹飞过战场（车外的一镜，不切）：从炮口外开始，贴着湖面两公里，打中以后镜头停在车外看着它炸。
用旧片那套战场（tools/film）：时间、位置、烟火都从那里来，这里只另摆几辆车、另给机位。
FILM=… python follow.py r|c 帧表达式 [w=1920] [spp=6]     r 底图 → $FILM/r2/follow，c 合成 → $FILM/c2/follow"""
import sys, os, math, numpy as np
sys.path.insert(0, os.environ["W"]+"/tools/film")
import bpy, battle as B, shots2, still
from battle import UN, EV, ap
from mathutils import Matrix
FPS = 24.0; N = 208; T_IMP = 5.35      # 全长 13 拍；第几秒打中
E = next(e for e in EV if e["who"] == "C2"); M0, HIT = E["muz"].copy(), E["hit"].copy(); RNG = E["range"]; FLY = E["Th"]-E["T"]; D = E["dir"].copy(); DH = np.array([D[0], D[1], 0]); DH /= np.linalg.norm(DH); RT = np.array([DH[1], -DH[0], 0]); TF = E["T"]
def ss(x, a=0., b=1.): t = min(max((x-a)/(b-a), 0), 1); return t*t*(3-2*t)
def wob(t, s, f=1.0): return B.wob(t, s, f)
from scipy.interpolate import PchipInterpolator
# 屏幕上的秒 → 炮弹飞了多远：头一秒慢（刚从火里出来），中间快，快打中时又慢下来
_u = PchipInterpolator([0, 0.45, 1.0, 1.7, 2.6, 3.6, 4.4, 4.95, T_IMP], [2.0, 6.0, 26.0, 170.0, 560.0, 1120.0, 1620.0, RNG-60, RNG])
_v = PchipInterpolator([0, 0.35, 0.95, 1.35, 1.9, 3.6], [0, 0.030, 0.095, 0.24, 0.62, 1.95])      # 打中以后先放慢，再回到正常速度
def uof(t): return float(_u(min(max(t, 0), T_IMP)))
def Tof(t): return TF+uof(t)/RNG*FLY if t <= T_IMP else E["Th"]+float(_v(t-T_IMP))
def shell(T): x = min(max((T-TF)/FLY, 0), 1); return M0+(HIT-M0)*x+np.array([0, 0, 4.9*FLY*FLY*x*(1-x)])
def at(a, b, h=0.0): p = M0+DH*a+RT*b; p[2] = float(B.land()(p[0], p[1]))+h; return p
# ---------------------------------------------------------------- 沿路另外摆的东西：（沿弹道, 往右, 谁, 车头偏几度, 烧了多久）
WRECK = [(215, -8.5, "K1", 40, 95), (440, 9.0, "K2", -70, 60), (680, -9.5, "F9", 25, 140), (905, 9.0, "F10", 150, 75), (1130, -10.0, "F11", -35, 210), (1345, 11, "F12", 80, 50)]
LIVE = [(120, 17, "I1", 6), (290, -24, "I2", -8), (560, 26, "I3", 10), (790, -30, "I4", -4)]
BURST = [(350, -15, 0.42), (590, 14, 0.55), (800, -8, 0.30), (1010, 18, 0.60), (1240, -9, 0.36), (1450, 15, 0.5)]      # 炮弹经过时已经炸开多久
def waves(ld):
    """盐湖面上横着几道低低的沙浪：低太阳一照，一明一暗往后扫，才看得出快"""
    o = M0[:2].copy(); r = np.random.RandomState(9); W_ = [(2*math.pi/L, a, r.rand()*6.28, r.uniform(-.35, .35)) for L, a in ((83, .30), (47, .22), (29, .13), (13.5, .05), (6.1, .018))]
    def f(x, y, h):
        a = (x-o[0])*DH[0]+(y-o[1])*DH[1]; b = (x-o[0])*RT[0]+(y-o[1])*RT[1]; k = np.clip((a-25)/60, 0, 1)*np.clip((RNG+500-a)/300, 0, 1)*np.clip((520-np.abs(b))/200, 0, 1); z = 0
        for w, A, p, t in W_: q = np.sin(w*(a+b*t)+p+1.3*np.sin(b*0.021+p)); z = z+A*(q+0.35*q*q-0.17)
        return h+z*k
    ld.mods.append(f)
def rocks(st):
    """沿着弹道撒石头"""
    r = np.random.RandomState(4); ob = st.prop("namaqualand_stones_01", "LOD2")+st.prop("namaqualand_rocks_01", "LOD3"); ld = B.land(); n = 5200; a = r.uniform(4, RNG+60, n); b = r.standard_t(2.0, n)*9.0; b = np.where(np.abs(b) > 90, r.uniform(-90, 90, n), b); X = M0[None, :2]+DH[None, :2]*a[:, None]+RT[None, :2]*b[:, None]; z = ld(X[:, 0], X[:, 1]); s = r.lognormal(0, .55, n)*0.75
    for i in range(n): o = ob[r.randint(len(ob))].copy(); q = float(min(s[i], 3.0)); o.matrix_world = Matrix.Translation((X[i, 0], X[i, 1], float(z[i])-0.02*q)) @ Matrix.Rotation(r.rand()*6.28, 4, "Z") @ Matrix.Scale(q, 4); bpy.context.scene.collection.objects.link(o)
def dress():
    waves(B.land())
    c2 = UN["C2"]; h = c2.hull(TF); f = np.array([h[0, 1], h[1, 1]]); f /= np.linalg.norm(f); g = np.array([f[1], -f[0]]); q = c2.pos(TF, 0)[:2]; rel = lambda a, b: (lambda v: (float(v@f), float(v@g)))(at(a, b)[:2]-q); F = {}
    for a, b, k, th in LIVE: F[k] = (*rel(a, b), th)
    for a, b, k, th, age in WRECK: F[k] = (*rel(a, b), th); UN[k].dead = (TF-age, "burn")
    still.place(TF, "C2", F); UN["R9"].dead = (E["Th"]+0.10, "cook")
    for i, (a, b, hgt, dh) in enumerate(((520, -16, 21.0, 4), (610, 24, 26.0, -3))): UN[f"Z{i+1}"] = still.Fly(TF+0.3, at(a, b, hgt), math.degrees(math.atan2(DH[1], DH[0]))+dh, v=52.0, bank=(4, -3)[i], seed=i)
    B.ARTY[:] = [(TF+a/RNG*FLY-age, *at(a, b)[:2], 1.0) for a, b, age in BURST]
def cam(t):
    T = Tof(t); s = shell(T); k = ss(t, 0.3, 1.6); d = 1.75+0.55*k-0.45*ss(t, 4.2, T_IMP); w = np.array([wob(t, 5, 0.6), wob(t, 6, 0.5), wob(t, 7, 0.7)]); up = 0.30+0.16*k; side = 0.42*math.sin(0.9*t+0.6)*k; p = s-DH*d+np.array([0, 0, up])+RT*side; g = s+DH*16.0+np.array([0, 0, 0.1]); j = 0.035*(0.4+k); p = p+(DH*0+RT*w[0]+np.array([0, 0, w[2]]))*j*1.6
    if t > T_IMP-0.60:      # 收住：先停在车外十来米看命中，火起来再被推远
        e = max(0.0, t-T_IMP); q = ss(t, T_IMP-0.60, T_IMP+0.12); back = ss(e, 0.95, 2.3); stop = HIT-DH*(10.5+17.0*back)+RT*(-6.0-4.0*back-0.5*e); stop[2] = float(B.land()(stop[0], stop[1]))+1.55+1.3*back; p = p*(1-q)+stop*q; g = g*(1-q)+(HIT+np.array([0, 0, 0.35+3.6*ss(e, 0.95, 2.4)]))*q; hit = 0.05*math.exp(-e/0.30)*(e > 0)+0.22*math.exp(-max(0, e-1.0)/0.5)*(e > 1.0); p = p+(RT*wob(t*9, 11)+np.array([0, 0, wob(t*9, 12)]))*hit
    L = float(B.land()(p[0], p[1])); p[2] = max(p[2], L+0.55); ro = math.radians(5.0*math.sin(0.9*t+1.9)*k*(1-ss(t, T_IMP-0.6, T_IMP))); return shots2.look(p, g, ro), 24.0+4.0*ss(t, T_IMP-0.4, T_IMP+0.2)
class Follow(shots2.Shot):
    _t = 0.0
    def T(s, t): s._t = t; return Tof(t)
    @property
    def rate(s): h = 1/96; return (Tof(s._t+h)-Tof(s._t-h))/(2*h)
    @rate.setter
    def rate(s, v): pass
class Round:
    """炮弹：细长的弹体、几片尾翼，远看就是一根发亮的针"""
    near = False; u = None; own = {}; box = {}
    def __init__(s):
        import bmesh; bm = bmesh.new(); P = [(-0.36, 0.0), (-0.36, 0.018), (0.22, 0.018), (0.34, 0.006), (0.36, 0.0)]; n = 24; R = [[bm.verts.new((r*math.cos(a), y, r*math.sin(a))) for a in np.linspace(0, 2*math.pi, n, endpoint=False)] for y, r in P]; [bm.faces.new((R[i][j], R[i+1][j], R[i+1][(j+1) % n], R[i][(j+1) % n])) for i in range(1, len(P)-2) for j in range(n)]
        for i in range(4): a = i*math.pi/2+0.4; c, q = math.cos(a), math.sin(a); v = [bm.verts.new((x*c, y, x*q)) for x, y in ((0.016, -0.24), (0.016, -0.36), (0.060, -0.37), (0.060, -0.33))]; bm.faces.new(v)
        me = bpy.data.meshes.new("shell"); bm.to_mesh(me); bm.free(); m = bpy.data.materials.new("shellm"); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]; b.inputs["Base Color"].default_value = (0.045, 0.045, 0.048, 1); b.inputs["Metallic"].default_value = 1.0; b.inputs["Roughness"].default_value = 0.42; me.materials.append(m); o = bpy.data.objects.new("shell", me); bpy.context.scene.collection.objects.link(o); s.o = {"body": o}; s.j = dict(lo=(-.1, -.4, -.1), hi=(.1, .4, .1)); s.fn = s.mat
    def mat(s, T):
        if T > E["Th"]: return np.diag([1, 1, 1, 1.0])*1.0+np.array([[0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, -900], [0, 0, 0, 0]])
        p = shell(T); d = shell(T+1e-4)-shell(T-1e-4); d /= np.linalg.norm(d); x = np.cross(d, [0, 0, 1.0]); x /= np.linalg.norm(x); z = np.cross(x, d); M = np.eye(4); M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = x, d, z, p; return M
    def pose(s, T): return {"body": s.mat(T)}
    def deform(s, a, b): pass
    def look(s, T): pass
def make():
    dress(); units = [f"C{i}" for i in range(1, 9)]+[k for _, _, k, _ in LIVE]+[w[2] for w in WRECK]+shots2.COL
    S = Follow("follow", TF, N/FPS, cam, units, spp=6, nearr=120, trackr=0, tracks=[], dustk=1.6, extra=lambda st: (rocks(st), [Round()])[1]+[st.z10(UN[k].pose) for k in ("Z1", "Z2")], sun=(math.degrees(math.atan2(DH[1], DH[0]))-24.0, 8.0), _mesh=dict(c=at(700, 0)[:2], az=math.atan2(DH[1], DH[0]), fov=6.0, near=6.0, nr=1500, na=1700), far=9000.0, lit=None); shots2.SH["follow"] = S; return S
if __name__ == "__main__":
    m = sys.argv[1]; fl = sys.argv[2]; o = dict(a.split("=") for a in sys.argv[3:]); w = o.get("w", "1920"); spp = o.get("spp", "6"); F = os.environ["FILM"]; tag = "" if w == "1920" else "_"+w; make()
    if m == "r": import stage; sys.argv = ["stage.py", "follow", "--w", w, "--spp", spp, "--frames", fl, "--out", f"{F}/r2/follow{tag}"]; stage.main()
    else:
        import fx2; of = fx2.shotfx; hz = fx2.amb(2, 300, 0.45, mo=40)
        def shotfx(c, e, T, mpx):
            """自己跟着的这一发不画曳光（线会从镜头里穿过去），只在弹尾留一点光"""
            if e is not E: return of(c, e, T, mpx)
            if T-TF < 0.05: k = dict(e, Th=e["T"]-1.0); of(c, k, T, mpx) if T >= TF else None
            if T < e["Th"]: p = shell(T)-D*0.40; fx2.glowball(c, p, 0.035, (1, 0.62, 0.30), 26.0); fx2.glowball(c, p, 0.16, (1, 0.45, 0.16), 1.1)
        fx2.shotfx = shotfx; fx2.AMB["follow"] = lambda c: (fx2.arty(c, c.S_.T(c.tl), 1), hz(c)); fx2.OV_["follow"] = dict(ex=0.50, beta=0.00022, hs=140.0, scat=0.55, g=0.74, sat=1.10); sys.argv = ["fx2.py", "follow", "--w", w, "--src", f"{F}/r2/follow{tag}", "--out", f"{F}/c2/follow{tag}", "--frames", fl, "--th", o.get("th", "3")]+(["--jpg"] if "jpg" in o else []); fx2.main()
