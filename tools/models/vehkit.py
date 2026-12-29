"""载具细节零件库：螺栓、吊耳、把手、拖钩、卸扣、工兵工具、潜望镜、灯、油桶、帆布卷……全是真模型，尺寸照实物（米）。
每个零件自己的坐标：+y 朝外（贴着装甲板往外），x 是长边，底面在 y = 0。面用 kittex.py 那张共用材质图。
  python vehkit.py 输出.jpg      把全部零件摆出来看（要 bpy）"""
import sys, os, math, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kittex import REG, PAINT, N as TEX
U = lambda v: np.asarray(v, float)/max(np.linalg.norm(v), 1e-12)
def frame(y, x=(1, 0, 0)):
    """y 朝哪、x 大致朝哪 → 3×3（列是 x y z）"""
    y = U(y); x = np.asarray(x, float); x = x-y*(x@y)
    if np.linalg.norm(x) < 1e-6: x = np.cross(y, [0, 0, 1.0]) if abs(y[2]) < .9 else np.cross(y, [1.0, 0, 0])
    x = U(x); return np.stack([x, y, np.cross(x, y)], 1)
def rot(ax, deg): a = math.radians(deg); x, y, z = U(ax); c, s = math.cos(a), math.sin(a); C = 1-c; return np.array([[c+x*x*C, x*y*C-z*s, x*z*C+y*s], [y*x*C+z*s, c+y*y*C, y*z*C-x*s], [z*x*C-y*s, z*y*C+x*s, c+z*z*C]])
class B:
    """攒面的：每个面几个点、哪种材质、贴图坐标（毫米，区内）、圆滑组（同组的相邻面接着圆滑）"""
    def __init__(s, seed=1): s.f = []; s.r = np.random.RandomState(seed); s.g = 0
    def sm(s): s.g += 1; return s.g
    def poly(s, P, mat="paint", uv=None, sm=0, along=None):
        P = np.asarray(P, float); n = np.zeros(3)
        for i in range(1, len(P)-1): n += np.cross(P[i]-P[0], P[i+1]-P[0])
        if np.linalg.norm(n) < 1e-12: return
        n = U(n)
        if uv is None:
            x, y, w, h = REG[mat]; a = U(along) if along is not None else None
            if a is None: a = np.array([1.0, 0, 0]) if abs(n[0]) < .75 else np.array([0, 0, 1.0])
            a = U(a-n*(a@n)) if np.linalg.norm(a-n*(a@n)) > 1e-6 else U(np.cross(n, [0, 1.0, 0])+1e-9); b = np.cross(n, a); q = np.stack([P@a, P@b], 1)*1000; q -= q.min(0); e = q.max(0); k = min(1.0, (w-4)/max(e[0], 1e-6), (h-4)/max(e[1], 1e-6)); q *= k; e = q.max(0); uv = q+2+s.r.rand(2)*np.maximum(np.array([w, h])-4-e, 0)
        s.f.append((P, mat, np.asarray(uv, float), n, sm))
    def quadstrip(s, A, B_, mat, ua, ub, va, vb, sm=0, close=False):
        """两排点之间铺一圈四边形；u 沿着排，v 从 A 到 B"""
        n = len(A); m = n if close else n-1
        for i in range(m): j = (i+1) % n; s.poly([A[i], A[j], B_[j], B_[i]], mat, [(ua[i], va), (ua[i+1], va), (ub[i+1], vb), (ub[i], vb)], sm)
    # ---------------------------------------------------------------- 基本形
    def box(s, c, size, mat="paint", bev=.0025, R=None, edge="edge", skip=""):
        """倒角的方盒。skip：不要的面（"d" 底）"""
        c = np.asarray(c, float); h = np.asarray(size, float)/2; R = np.eye(3) if R is None else np.asarray(R, float); b = min(bev, h.min()*.6); T = lambda p: c+R@np.asarray(p, float); e_ = edge if mat in PAINT else mat
        for ax in range(3):
            for sg in (-1, 1):
                if "d" in skip and ax == 1 and sg < 0: continue
                i, j = (ax+1) % 3, (ax+2) % 3; P = []
                for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1)): p = np.zeros(3); p[ax] = sg*h[ax]; p[i] = u*(h[i]-b); p[j] = v*(h[j]-b); P.append(T(p))
                s.poly(P if sg > 0 else P[::-1], mat, along=R[:, int(np.argmax(np.where(np.arange(3) == ax, -1, h)))])
        if b < 6e-4: return
        for ax in range(3):      # 十二条棱
            i, j = (ax+1) % 3, (ax+2) % 3
            for si in (-1, 1):
                for sj in (-1, 1):
                    if "d" in skip and ((i == 1 and si < 0) or (j == 1 and sj < 0)): continue
                    p = lambda a, u, v: T([dict(zip((ax, i, j), (a, u, v)))[k] for k in range(3)]); L = h[ax]-b; Q = [p(-L, si*h[i], sj*(h[j]-b)), p(L, si*h[i], sj*(h[j]-b)), p(L, si*(h[i]-b), sj*h[j]), p(-L, si*(h[i]-b), sj*h[j])]; l = min(L*2000, REG[e_][2]-6 if e_ in REG else 100); u0 = s.r.rand()*max(REG[e_][2]-4-l, 0)+2; hh = REG[e_][3]; w_ = min(b*1414*2.2, hh-2) if e_ == "edge" else b*1414; v0 = (hh-w_)/2 if e_ == "edge" else s.r.rand()*max(hh-w_-2, 0)+1; uv = [(u0, v0), (u0+l, v0), (u0+l, v0+w_), (u0, v0+w_)]
                    if si*sj < 0: Q, uv = Q[::-1], uv[::-1]
                    s.poly(Q, e_, uv)
        for sx in (-1, 1):
            for sy in (-1, 1):
                for sz in (-1, 1):
                    if "d" in skip and sy < 0: continue
                    q = [T([sx*h[0], sy*(h[1]-b), sz*(h[2]-b)]), T([sx*(h[0]-b), sy*h[1], sz*(h[2]-b)]), T([sx*(h[0]-b), sy*(h[1]-b), sz*h[2]])]; s.poly(q if sx*sy*sz > 0 else q[::-1], e_, [(5, 6), (8, 6), (6, 10)])
    def lathe(s, prof, n=16, mat="paint", c=(0, 0, 0), R=None, crease=32, umax=None):
        """prof：[(半径, 高度[, 这一段的材质])]，绕 y 转一圈；两段夹角大于 crease 的是硬边"""
        c = np.asarray(c, float); R = np.eye(3) if R is None else np.asarray(R, float); a = np.arange(n)*2*np.pi/n; T = lambda r, y: [c+R@np.array([r*math.cos(t), y, -r*math.sin(t)]) for t in a]; g = s.sm(); last = None
        for (r0, y0, *m0), (r1, y1, *m1) in zip(prof[:-1], prof[1:]):
            d = np.array([r1-r0, y1-y0])*1000; l = np.hypot(*d); m = m1[0] if m1 else mat
            if l < 1e-4: continue
            if last is not None and math.degrees(math.acos(np.clip(d@last/l/np.hypot(*last), -1, 1))) > crease: g = s.sm()
            last = d; w, h = REG[m][2:]
            if r0 < 1e-6 or r1 < 1e-6:      # 盖子
                r, y = (r1, y1) if r0 < 1e-6 else (r0, y0); y_ = y0 if r0 < 1e-6 else y1; P = T(r, y); k = min(1, (min(w, h)-4)/(2000*r)); o = np.array([w/2, h/2]); uv = [o+1000*r*k*np.array([math.cos(t), math.sin(t)]) for t in a]
                if abs(y_-y) < 1e-6: s.poly(P if r0 > 1e-6 else P[::-1], m, uv if r0 > 1e-6 else uv[::-1], g)
                else:
                    ce = c+R@np.array([0, y_, 0])
                    for i in range(n): j = (i+1) % n; q = [P[i], P[j], ce]; t = [uv[i], uv[j], o]; s.poly(q if r0 > 1e-6 else q[::-1], m, t if r0 > 1e-6 else t[::-1], g)
                continue
            A, B_ = T(r0, y0), T(r1, y1); per = 2000*np.pi*max(r0, r1); rep = max(1, int(np.ceil(per/(w-4)))); st = max(1, n//rep); lv = min(l, h-4); v0 = s.r.rand()*max(h-4-lv, 0)+2
            for i in range(n): j = (i+1) % n; k = i % st; u0, u1 = 2+(w-4)*min(1, per/rep/(w-4))*k/st, 2+(w-4)*min(1, per/rep/(w-4))*(k+1)/st; s.poly([A[i], A[j], B_[j], B_[i]], m, [(u0, v0), (u1, v0), (u1, v0+lv), (u0, v0+lv)], g)
    def cyl(s, c, ax, r, h, n=14, mat="paint", bev=.002, cap=(True, True), side=None, capmat=None):
        """沿 ax 的圆柱，c 是底面中心"""
        b = min(bev, r*.4, h*.4); e_ = "edge" if mat in PAINT else mat; cm = capmat or mat; p = ([(0, 0), (r-b, 0, cm), (r, b, e_)] if cap[0] else [(r, 0)])+([(r, h-b, side or mat), (r-b, h, e_), (0, h, cm)] if cap[1] else [(r, h, side or mat)]); s.lathe(p, n, mat, c, frame(ax))
    def tube(s, P, r, n=8, mat="paint", cap=True, closed=False, uper=None, r2=None):
        """沿一条折线扫一根圆棍（把手、钢缆、管线）。钢缆那种材质：一圈铺满高度，长度按毫米循环"""
        P = [np.asarray(p, float) for p in P]; m = len(P); D = [U(P[min(i+1, m-1) if not closed else (i+1) % m]-P[max(i-1, 0) if not closed else (i-1) % m]) for i in range(m)]; x = frame(D[0])[:, 0]; g = s.sm(); a = np.arange(n)*2*np.pi/n; Rg = []; w, h = REG[mat][2:]; L = 0.0; pl = mat in ("cable", "rope", "strap", "wood", "bark"); q = [r]*m if r2 is None else list(np.linspace(r, r2, m)) if np.isscalar(r2) else list(r2)
        for i in range(m): x = U(x-D[i]*(x@D[i])); y = np.cross(D[i], x); Rg.append([P[i]+q[i]*(x*math.cos(t)+y*math.sin(t)) for t in a])
        V = [2+(h-4)*k/n for k in range(n+1)] if pl else [2+min(h-4, 2000*np.pi*r)*k/n for k in range(n+1)]
        for i in range(m if closed else m-1):
            A, B_ = Rg[i], Rg[(i+1) % m]; l = np.linalg.norm(P[(i+1) % m]-P[i])*1000; k = int(np.ceil(l/(w*.92)))      # 太长的一段切开，一截不超过材质的长度
            for t in range(k):
                f0, f1 = t/k, (t+1)/k; seg = l/k; u0 = L % w
                if u0+seg > w-2: u0 = 2+s.r.rand()*max(w-4-seg, 0)
                a0 = [A[j]*(1-f0)+B_[j]*f0 for j in range(n)]; a1 = [A[j]*(1-f1)+B_[j]*f1 for j in range(n)]; L = u0+seg
                for j in range(n): j1 = (j+1) % n; s.poly([a0[j], a0[j1], a1[j1], a1[j]], mat, [(u0, V[j]), (u0, V[j+1]), (u0+seg, V[j+1]), (u0+seg, V[j])], g)
        if cap and not closed: s.poly(Rg[0][::-1], mat if not pl else ("wood" if mat in ("wood", "bark") else "steel")); s.poly(Rg[-1], mat if not pl else ("wood" if mat in ("wood", "bark") else "steel"))
    def prism(s, poly, h, mat="paint", bev=.002, c=(0, 0, 0), R=None, both=False, smooth=False):
        """xz 平面上的多边形（逆着 y 看是逆时针也行，自己会转正）往 +y 拉 h，上沿倒角"""
        q = np.asarray(poly, float); ar = 0.5*np.sum(q[:, 0]*np.roll(q[:, 1], -1)-np.roll(q[:, 0], -1)*q[:, 1]); q = q[::-1] if ar > 0 else q; c = np.asarray(c, float); R = np.eye(3) if R is None else np.asarray(R, float); n = len(q); e_ = "edge" if mat in PAINT else mat
        def inset(d):
            o = []
            for i in range(n):
                a, b, k = q[i-1], q[i], q[(i+1) % n]; u, v = U(b-a), U(k-b); n1, n2 = np.array([u[1], -u[0]]), np.array([v[1], -v[0]]); m = n1+n2; o.append(b-m*d/max(1+n1@n2, .35)*(-1 if ar == 0 else 1))
            return np.array(o)
        T = lambda p, y: [c+R@np.array([x, y, z]) for x, z in p]; b = min(bev, h*.45); inn = inset(b)
        if np.ptp(inn[:, 0]) > np.ptp(q[:, 0]): inn = inset(-b)
        g = s.sm() if smooth else 0; top, mid, bot = T(inn, h), T(q, h-b), T(q, b if both else 0)
        s.poly(top, mat); s.poly((T(inn, 0) if both else bot)[::-1], mat); per = np.r_[0, np.cumsum(np.linalg.norm(np.roll(q, -1, 0)-q, axis=1))]*1000
        for lo, up, m in ((bot, mid, mat), (mid, top, e_))+(((T(inn, 0), bot, e_),) if both else ()):
            w, hh = REG[m][2:]
            for i in range(n):
                j = (i+1) % n; l = np.linalg.norm(lo[j]-lo[i])*1000
                if smooth and m not in ("edge",): u0 = per[i] % max(w-l-4, 1)+2; t = min(np.linalg.norm(up[i]-lo[i])*1000, hh-4); uv = [(u0, 2), (u0+min(l, w-4), 2), (u0+min(l, w-4), 2+t), (u0, 2+t)]; s.poly([lo[i], lo[j], up[j], up[i]], m, uv, g)
                elif m == "edge": l_ = min(l, w-6); u0 = 2+s.r.rand()*(w-4-l_); s.poly([lo[i], lo[j], up[j], up[i]], m, [(u0, 4), (u0+l_, 4), (u0+l_, 14), (u0, 14)], g)
                else: s.poly([lo[i], lo[j], up[j], up[i]], m, None, g, along=lo[j]-lo[i])
    def bolt(s, c=(0, 0, 0), y=(0, 1, 0), af=.024, h=.010, washer=True, mat="paint", tw=None, x=None):
        """六角头螺栓：af 对边"""
        R = frame(y, x if x is not None else (1, 0, 0))@rot([0, 1, 0], s.r.rand()*60 if tw is None else tw); c = np.asarray(c, float); r = af/math.sqrt(3); y0 = 0
        if washer: s.lathe([(r*1.42, 0), (r*1.42, .0022, mat), (r*1.30, .0032, "edge" if mat in PAINT else mat), (r*.8, .0032, mat)], 10, mat, c, R, 20); y0 = .003
        a = np.arange(6)*np.pi/3; e_ = "edge" if mat in PAINT else mat; T = lambda k, yy: [c+R@np.array([r*k*math.cos(t), yy, -r*k*math.sin(t)]) for t in a]; L0, L1, L2 = T(1, y0), T(1, y0+h*.82), T(.84, y0+h)
        for i in range(6): j = (i+1) % 6; s.poly([L0[i], L0[j], L1[j], L1[i]], mat); s.poly([L1[i], L1[j], L2[j], L2[i]], e_, [(20+i*9, 5), (28+i*9, 5), (28+i*9, 12), (20+i*9, 12)])
        s.poly(L2, mat)
    def band(s, P, w, t, mat="paint", ax=(1, 0, 0), edge=None):
        """弯成形的扁铁 / 带子：P 是外皮中线上的点，ax 是带子宽的方向"""
        P = [np.asarray(p, float) for p in P]; ax = U(ax); g = s.sm(); e_ = edge or ("edge" if mat in PAINT else mat); W, H = REG[mat][2:]; u = 3.0+s.r.rand()*30; m = len(P); D = [U(P[min(i+1, m-1)]-P[max(i-1, 0)]) for i in range(m)]; N = [U(np.cross(ax, d)) for d in D]; h = min(w*1000, H-4)
        for i in range(m-1):
            a, b, na, nb_ = P[i], P[i+1], N[i], N[i+1]; l = np.linalg.norm(b-a)*1000; u = 3.0 if u+l > W-3 else u; x = ax*w/2; s.poly([a-x, a+x, b+x, b-x], mat, [(u, 2), (u, 2+h), (u+l, 2+h), (u+l, 2)], g)
            for sg in (-1, 1): q = [a+x*sg, a+x*sg-na*t, b+x*sg-nb_*t, b+x*sg]; s.poly(q if sg > 0 else q[::-1], e_, None)
            u += l
    def small(s, c, y=(0, 1, 0), r=.0085, h=.006, mat="paint", tw=0.3):
        """最省面的六角头"""
        R = frame(y); a = np.arange(6)*np.pi/3+tw; T = lambda k, yy: [np.asarray(c, float)+R@np.array([r*k*math.cos(t), yy, -r*k*math.sin(t)]) for t in a]; lo, up = T(1.12, 0), T(.94, h); e_ = "edge" if mat in PAINT else mat
        for i in range(6): j = (i+1) % 6; s.poly([lo[i], lo[j], up[j], up[i]], e_, [(20+i*9, 5), (28+i*9, 5), (28+i*9, 13), (20+i*9, 13)])
        s.poly(up, mat)
    def rivet(s, c=(0, 0, 0), y=(0, 1, 0), r=.009, mat="paint", n=7): s.lathe([(r, 0), (r*.92, r*.34, mat), (r*.62, r*.62, mat), (0, r*.72, mat)], n, mat, c, frame(y), 60)
    def add(s, o, c=(0, 0, 0), R=None, k=1.0):
        """把另一堆面搬过来"""
        R = np.eye(3) if R is None else np.asarray(R, float); c = np.asarray(c, float); g0 = s.g
        for P, m, uv, n, g in o.f: s.f.append(((P*k)@R.T+c, m, uv, R@n, g+g0 if g else 0))
        s.g += o.g
    # ---------------------------------------------------------------- 出三角形
    def mesh(s, crease=40):
        """→ P (n,3,3)、N (n,3,3)、UV (n,3,2)（整张图 0～1，v 往下）、漆面? (n,)"""
        near = {}; key = lambda p: tuple(np.round(p*20000).astype(int))
        for i, (P, m, uv, n, g) in enumerate(s.f):
            if g:
                for p in P: near.setdefault((g, key(p)), []).append(i)
        cc = math.cos(math.radians(crease)); oP, oN, oT, oM = [], [], [], []; ar = [np.linalg.norm(sum(np.cross(P[i]-P[0], P[i+1]-P[0]) for i in range(1, len(P)-1))) for P, *_ in s.f]
        for i, (P, m, uv, n, g) in enumerate(s.f):
            N_ = [n]*len(P)
            if g: N_ = [U(sum(s.f[j][3]*ar[j] for j in near[(g, key(p))] if s.f[j][3]@n > cc)) for p in P]
            x, y, w, h = REG[m]; t = (np.asarray(uv)+(x, y))/TEX
            for k in range(1, len(P)-1): oP.append((P[0], P[k], P[k+1])); oN.append((N_[0], N_[k], N_[k+1])); oT.append((t[0], t[k], t[k+1])); oM.append(m in PAINT)
        return np.array(oP), np.array(oN), np.array(oT), np.array(oM, bool)
def arc(c, a, b, r, t0, t1, n): return [np.asarray(c, float)+r*(np.asarray(a, float)*math.cos(t)+np.asarray(b, float)*math.sin(t)) for t in np.linspace(math.radians(t0), math.radians(t1), n)]
X, Y, Z = np.eye(3)
K = {}
def part(f): K[f.__name__] = f; return f
# ================================================================ 紧固件
@part
def bolt36(): b = B(1); b.bolt(af=.036, h=.015); return b
@part
def bolt24(): b = B(2); b.bolt(af=.024, h=.010); return b
@part
def bolt17(): b = B(3); b.bolt(af=.017, h=.007, washer=False); return b
@part
def capscrew():
    """内六角沉头螺钉：装甲模块上常见"""
    b = B(4); b.lathe([(.017, 0), (.017, .0035), (.0145, .006, "edge"), (.0085, .006), (.0080, .0015, "dark"), (0, .0015, "dark")], 12, "paint", crease=25); return b
@part
def rivet18(): b = B(5); b.rivet(); return b
@part
def wingnut():
    b = B(6); b.lathe([(.010, 0), (.010, .010), (.007, .014, "edge"), (0, .014)], 8, "steel", crease=25)
    for sg in (-1, 1): b.prism([(sg*.006, -.0025), (sg*.024, -.0025), (sg*.024, .0025), (sg*.006, .0025)], .014, "steel", .001, (0, .008, 0))
    return b
# ================================================================ 把手、吊耳、拖挂
def _grab(L, H, r, seed):
    b = B(seed); R_ = .026; P = [(-L/2, 0, 0), (-L/2, H-R_, 0)]+arc((-L/2+R_, H-R_, 0), -X, Y, R_, 0, 90, 5)[1:]+arc((L/2-R_, H-R_, 0), Y, X, R_, 0, 90, 5)+[(L/2, 0, 0)]; b.tube(P, r, 8, "paint", cap=False)
    for sg in (-1, 1): b.lathe([(r*2.3, 0), (r*2.3, .003), (r*1.05, .008, "weld")], 10, "paint", (sg*L/2, 0, 0), crease=25)
    return b
@part
def grab12(): return _grab(.13, .055, .006, 11)
@part
def grab25(): return _grab(.26, .065, .008, 12)
@part
def grab40(): return _grab(.42, .075, .009, 13)
@part
def step():
    """蹬车的脚蹬：扁钢弯的"""
    b = B(14); b.band([(-.17, .003, 0), (-.134, .003, 0), (-.130, .012, 0), (-.130, .150, 0), (-.118, .166, 0), (-.100, .172, 0), (.100, .172, 0), (.118, .166, 0), (.130, .150, 0), (.130, .012, 0), (.134, .003, 0), (.17, .003, 0)], .036, .008, ax=(0, 0, -1))
    b.band([(.121, .012, 0), (.121, .148, 0), (.112, .160, 0), (.098, .164, 0), (-.098, .164, 0), (-.112, .160, 0), (-.121, .148, 0), (-.121, .012, 0)], .036, .0005, ax=(0, 0, 1))
    for x in np.linspace(-.085, .085, 6): b.box((x, .174, 0), (.007, .004, .034), "edge", 0)
    for sg in (-1, 1): b.small((sg*.152, .003, 0), r=.010, h=.008)
    return b
@part
def liftring():
    """吊环：焊在板上的座 + 一个环"""
    b = B(15); b.box((0, .010, 0), (.085, .020, .05), "paint", .004); O = np.array([0, .048, 0]); b.tube(arc(O, X, Y, .034, -52, 232, 15), .0095, 8, "paint"); return b
@part
def liftlug():
    """钢板割的吊耳，带孔"""
    b = B(16); n = 11; out = [(-.055, 0)]+[(.045*math.cos(t), .060+.045*math.sin(t)) for t in np.linspace(math.pi, 0, n)]+[(.055, 0)]; hole = [(.020*math.cos(t), .060+.020*math.sin(t)) for t in np.linspace(math.pi, 0, n)]; hl = [(.020*math.cos(t), .060-.020*math.sin(t)) for t in np.linspace(math.pi, 0, n)]
    for sg in (-1, 1):
        z = sg*.013; q = lambda p: np.array([p[0], p[1], z])
        for i in range(n-1): a = [q(out[i+1]), q(out[i+2]), q(hole[i+1]), q(hole[i])]; b.poly(a if sg < 0 else a[::-1], "paint")
        lo = [(-.055, 0)]+[(-.045, .060)]+hl[:n//2+1]+[(0, 0)]; a = [q(p) for p in lo]; b.poly(a if sg > 0 else a[::-1], "paint"); lo = [(.055, 0)]+[(.045, .060)]+hl[n//2:][::-1]+[(0, 0)]; a = [q(p) for p in lo]; b.poly(a if sg < 0 else a[::-1], "paint")
    g = b.sm()
    for i in range(len(out)-1): p, r_ = out[i], out[i+1]; b.poly([(*p, -.013), (*p, .013), (*r_, .013), (*r_, -.013)], "edge", None, g)
    ring = hole+hl[::-1][1:-1]; g = b.sm()
    for i in range(len(ring)): p, r_ = ring[i], ring[(i+1) % len(ring)]; b.poly([(*r_, -.013), (*r_, .013), (*p, .013), (*p, -.013)], "steel", None, g)
    for sg in (-1, 1): b.tube([(-.058, .002, sg*.014), (.058, .002, sg*.014)], .0055, 6, "weld")
    return b
@part
def turhook():
    """炮塔吊钩：圆钢弯的 J 形"""
    b = B(17); P = [(0, 0, 0), (0, .040, 0)]+arc((.038, .040, 0), -X, Y, .038, 0, 175, 11)[1:]; b.tube(P, .0125, 10, "paint", r2=.0105); b.lathe([(.030, 0), (.030, .004), (.014, .014, "weld")], 12, "paint", crease=25); return b
@part
def towhook():
    """车首、车尾的锻钢牵引钩，带保险卡"""
    b = B(18); b.box((0, .014, 0), (.19, .028, .13), "cast", .005)
    for sx in (-1, 1):
        for sz in (-1, 1): b.bolt((sx*.072, .028, sz*.045), af=.030, h=.013)
    P = [(0, .02, 0), (0, .060, 0)]+arc((0, .105, .045), -Z, Y, .046, -50, 200, 13); b.tube(P, .026, 10, "cast", r2=[.030, .028]+[.024+.004*math.sin(i/12*math.pi) for i in range(13)]); b.box((0, .092, .012), (.022, .075, .009), "steel", .002, rot(X, -14)); b.cyl((-.020, .060, .004), X, .007, .040, 8, "steel"); return b
@part
def shackle():
    """D 形卸扣，横销两头带螺母"""
    b = B(19); b.box((0, .012, 0), (.15, .024, .11), "cast", .004)
    for sg in (-1, 1): b.prism([(-.028, -.012), (.028, -.012), (.022, .060), (-.022, .060)], .022, "cast", .003, (sg*.035-.011, .024, 0), np.stack([Z, X, Y], 1))
    b.cyl((-.066, .062, 0), X, .013, .132, 10, "steel"); b.bolt((.066, .062, 0), X, .030, .014, False, "steel"); P = [(-.030, .058, .006)]+[(-.030, .070, .030)]+arc((0, .098, .072), -X, U([0, .5, .86]), .044, -20, 200, 11)+[(.030, .070, .030), (.030, .058, .006)]; b.tube(P, .0125, 9, "cast"); return b
@part
def cableeye():
    """钢缆的索眼：铸钢套环"""
    b = B(20); b.tube(arc((.060, .018, 0), X, Z, .040, 0, 345, 17), .0135, 8, "steel", closed=True); b.lathe([(.016, 0), (.021, .008), (.019, .085), (.0145, .105)], 10, "steel", (.016, .018, 0), frame(-X)); return b
@part
def cableclamp():
    """压钢缆的卡子：座、压板、两颗螺栓"""
    b = B(21); b.box((0, .004, 0), (.040, .008, .105), "paint", .0); b.band([(0, .008, .048), (0, .012, .026)]+arc((0, .018, 0), Z, Y, .0215, 15, 165, 7)+[(0, .012, -.026), (0, .008, -.048)], .034, .0045)
    for sg in (-1, 1): b.small((0, .010, sg*.039), r=.0095, h=.008)
    return b
# ================================================================ 随车工具（都躺着，连卡箍）
def _clip(b, x, w=.055, h=.045):
    b.box((x, .003, 0), (.030, .006, w+.030), "paint", .001); P = [np.array([x, .004, -w/2]), np.array([x, h-.008, -w/2]), np.array([x, h, -w/2+.010]), np.array([x, h, w/2-.010]), np.array([x, h-.008, w/2]), np.array([x, .004, w/2])]
    for p, q in zip(P[:-1], P[1:]): d = q-p; b.box((p+q)/2, (.024, .0032, np.linalg.norm(d)+.001), "paint", .0008, frame(np.cross(d, X), X))
    b.cyl((x, h*.5, w/2+.002), Z, .006, .010, 8, "steel")
@part
def shovel():
    b = B(31); n = 8; b.tube([(-.52, .030, 0), (-.20, .030, 0), (.16, .030, 0), (.30, .030, 0)], .0165, 9, "wood"); b.tube([(-.52, .030, -.055), (-.52, .030, .055)], .0145, 8, "wood"); b.tube([(-.52, .030, 0), (-.46, .030, 0)], .020, 9, "dark"); b.tube([(.20, .030, 0), (.36, .028, 0)], .0195, 9, "dark", r2=.017)
    o = [(.34, -.045), (.36, -.090), (.40, -.105), (.54, -.100), (.60, -.070), (.635, 0), (.60, .070), (.54, .100), (.40, .105), (.36, .090), (.34, .045)]; b.prism([(x, z) for x, z in o], .006, "dark", .0015, (0, .020, 0), None, True); b.prism([(.34, -.012), (.52, -.004), (.52, .004), (.34, .012)], .010, "dark", .002, (0, .026, 0)); _clip(b, -.34); _clip(b, .06); return b
@part
def pickaxe():
    b = B(32); b.tube([(-.40, .034, 0), (0, .034, 0), (.40, .034, 0)], .019, 9, "wood", r2=[.017, .018, .023]); b.box((.41, .036, 0), (.060, .055, .060), "dark", .006); P = [(.415, .034, -.36), (.425, .036, -.22), (.425, .038, -.05), (.425, .038, .05), (.425, .036, .20), (.412, .034, .32)]; b.tube(P, .017, 6, "dark", r2=[.004, .012, .021, .021, .015, .012]); _clip(b, -.24); _clip(b, .16); return b
@part
def axe():
    b = B(33); b.tube([(-.38, .030, 0), (-.30, .031, .004), (.10, .030, 0), (.34, .030, 0)], .016, 9, "wood", r2=[.019, .015, .015, .018]); o = [(.27, -.032), (.36, -.032), (.37, .050), (.395, .150), (.34, .163), (.24, .158), (.262, .050)]; b.prism(o, .026, "dark", .008, (0, .017, 0), None, True); b.prism([(.395, .148), (.34, .162), (.24, .157), (.242, .148), (.34, .152)], .008, "steel", .002, (0, .026, 0)); _clip(b, -.22); _clip(b, .10); return b
@part
def sledge():
    b = B(34); b.tube([(-.42, .036, 0), (.30, .036, 0)], .0175, 9, "wood"); b.box((.325, .040, 0), (.068, .068, .170), "dark", .010)
    for sg in (-1, 1): b.box((.325, .040, sg*.088), (.060, .060, .012), "steel", .006)
    _clip(b, -.26); _clip(b, .10); return b
@part
def crowbar():
    b = B(35); P = [(-.70, .024, 0), (.56, .024, 0), (.62, .028, 0), (.66, .046, 0), (.695, .072, 0)]; b.tube(P, .0135, 6, "dark", r2=[.0135, .0135, .0135, .012, .006]); b.tube([(-.70, .024, 0), (-.78, .024, 0)], .0135, 6, "steel", r2=.004); _clip(b, -.42, .045, .036); _clip(b, .20, .045, .036); return b
@part
def wrench():
    """履带扳手"""
    b = B(36); b.tube([(-.34, .024, 0), (.30, .024, 0)], .014, 8, "steel"); b.lathe([(.020, -.03), (.034, -.02), (.034, .03), (.026, .035), (.024, -.005, "dark"), (0, -.005, "dark")], 10, "steel", (.33, .034, 0), None, 25); b.lathe([(.024, 0), (.024, .018), (.0, .018)], 8, "steel", (-.35, .016, 0), None, 25); _clip(b, -.18, .045, .036); _clip(b, .12, .045, .036); return b
@part
def saw():
    """两人锯，装在木鞘里"""
    b = B(37); b.box((0, .022, 0), (1.02, .030, .135), "wood", .003); b.box((0, .040, -.030), (1.10, .006, .110), "steel", .001)
    for sg in (-1, 1): b.tube([(sg*.545, .034, -.09), (sg*.575, .034, -.09), (sg*.575, .034, .055)], .013, 8, "wood")
    for x in (-.34, .34): b.box((x, .047, 0), (.038, .004, .150), "strap", .001); b.box((x, .024, .069), (.038, .046, .004), "strap", .001); b.box((x, .024, -.090), (.038, .046, .004), "strap", .001)
    return b
@part
def rods():
    """炮膛擦杆：一束，两条带子捆着"""
    b = B(38)
    for i, (y, z) in enumerate(((.020, -.038), (.020, 0), (.020, .038), (.053, -.019), (.053, .019))): b.tube([(-.72, y, z), (.70, y, z)], .0185, 9, "wood" if i % 2 else "paint"); b.cyl((.70, y, z), X, .0205, .050, 9, "brass"); b.cyl((-.75, y, z), X, .012, .032, 8, "steel")
    for x in (-.45, .02, .46): P = [(x, .002, -.066), (x, .034, -.062), (x, .076, -.026), (x, .076, .026), (x, .034, .062), (x, .002, .066)]; [b.box((np.array(p)+q)/2, (.034, .004, np.linalg.norm(np.array(q)-p)+.002), "strap", .0008, frame(np.cross(np.array(q)-p, X), X)) for p, q in zip(P[:-1], P[1:])]
    return b
@part
def extinguisher():
    b = B(39); b.lathe([(0, 0), (.050, 0), (.058, .012), (.058, .34), (.046, .375), (.020, .392), (.020, .410, "brass"), (0, .410, "brass")], 14, "paint", (-.20, .062, 0), frame(X)); b.box((.225, .072, 0), (.05, .030, .024), "brass", .003); b.box((.245, .095, 0), (.090, .008, .018), "black", .002)
    for x in (-.10, .08): b.lathe([(.0605, 0), (.0605, .030)], 14, "steel", (x, .062, 0), frame(X), 25); b.box((x+.015, .004, 0), (.030, .008, .135), "paint", .002)
    return b
# ================================================================ 观察、灯、天线
@part
def periscope():
    """潜望镜：斜顶铸壳，前脸玻璃凹进去"""
    b = B(51); w, d, h = .098, .062, .066; b.box((0, .005, .008), (.215, .010, .125), "paint", .003); P = lambda x, y, z: np.array([x, y+.010, z]); g0, g1 = .016, .052      # 玻璃从多高到多高
    F, Bk = -d/2, d/2+.022; hh = h
    b.poly([P(-w, 0, F), P(-w, hh, F), P(w, hh, F), P(w, 0, F)][::-1] if 0 else [P(w, 0, F), P(-w, 0, F), P(-w, g0, F), P(w, g0, F)], "paint"); b.poly([P(w, g1, F), P(-w, g1, F), P(-w, hh, F), P(w, hh, F)], "paint")
    for sg in (-1, 1): q = [P(sg*w, g0, F), P(sg*(w-.016), g0, F), P(sg*(w-.016), g1, F), P(sg*w, g1, F)]; b.poly(q if sg > 0 else q[::-1], "paint"); q = [P(sg*(w-.016), g0, F), P(sg*(w-.016), g0, F+.016), P(sg*(w-.016), g1, F+.010), P(sg*(w-.016), g1, F)]; b.poly(q if sg > 0 else q[::-1], "dark"); q = [P(sg*w, 0, F), P(sg*w, hh, F), P(sg*w, hh, F+.030), P(sg*w, .012, Bk), P(sg*w, 0, Bk)]; b.poly(q[::-1] if sg > 0 else q, "paint")
    i = w-.016; b.poly([P(i, g0, F+.016), P(-i, g0, F+.016), P(-i, g1, F+.010), P(i, g1, F+.010)], "glass"); b.poly([P(i, g0, F), P(-i, g0, F), P(-i, g0, F+.016), P(i, g0, F+.016)], "dark"); b.poly([P(i, g1, F+.010), P(-i, g1, F+.010), P(-i, g1, F), P(i, g1, F)], "dark"); b.poly([P(w, hh, F), P(-w, hh, F), P(-w, hh, F+.030), P(w, hh, F+.030)], "paint"); b.poly([P(w, hh, F+.030), P(-w, hh, F+.030), P(-w, .012, Bk), P(w, .012, Bk)], "paint"); b.poly([P(w, .012, Bk), P(-w, .012, Bk), P(-w, 0, Bk), P(w, 0, Bk)], "paint"); b.box((0, .010+hh+.003, F-.004), (2*w+.006, .006, .030), "edge", .002)
    for sx in (-1, 1):
        for sz in (-1, 1): b.bolt((sx*.096, .010, .008+sz*.050), af=.013, h=.006, washer=False)
    return b
@part
def headlight():
    """行军大灯：灯碗、玻璃、遮光罩、钢筋护栏"""
    b = B(52); R_ = frame(-Z); c = np.array([0, .115, .01]); b.box((0, .006, .02), (.15, .012, .12), "paint", .003); b.cyl((0, .010, .02), Y, .017, .040, 10, "paint"); b.lathe([(0, -.075), (.045, -.068), (.070, -.035), (.077, 0), (.080, .010), (.077, .018, "edge"), (.070, .018), (.068, .010, "steel")], 18, "paint", c, R_, 34); b.lathe([(.069, .010, "clear"), (.045, .016, "clear"), (0, .019, "clear")], 18, "clear", c, R_, 60); b.lathe([(.082, .014), (.082, .062), (.079, .062, "edge"), (.079, .016, "dark")], 9, "paint", c, R_@rot(Y, 0), 25)
    for sg in (-1, 1): b.tube([(sg*.085, .010, .075), (sg*.092, .150, .055), (sg*.092, .205, -.010), (sg*.092, .175, -.095), (sg*.088, .010, -.105)], .0075, 7, "paint")
    b.tube([(-.092, .205, -.010), (.092, .205, -.010)], .0075, 7, "paint"); b.tube([(-.090, .100, -.101), (.090, .100, -.101)], .0065, 7, "paint"); b.tube([(0, .205, -.010), (0, .175, -.095), (0, .010, -.105)], .0065, 7, "paint"); return b
@part
def nightlamp():
    """防空灯：猫眼罩"""
    b = B(53); R_ = frame(-Z); c = np.array([0, .066, 0]); b.box((0, .005, 0), (.09, .010, .075), "paint", .002); b.cyl((0, .008, 0), Y, .010, .030, 8, "paint"); b.lathe([(0, -.050), (.032, -.044), (.044, -.010), (.046, .024), (.042, .028, "edge"), (0, .028)], 14, "paint", c, R_, 34); b.box(c+[0, .004, -.030], (.050, .008, .006), "clear", .001); b.box(c+[0, .018, -.040], (.064, .004, .024), "paint", .001, rot(X, 14)); return b
@part
def marker():
    """示廓灯：小圆灯，红"""
    b = B(54); b.lathe([(.030, 0), (.030, .012), (.024, .018, "edge"), (.021, .018), (.020, .034, "red"), (.012, .043, "red"), (0, .045, "red")], 12, "paint", crease=40); return b
@part
def markera():
    b = B(55); b.lathe([(.030, 0), (.030, .012), (.024, .018, "edge"), (.021, .018), (.020, .034, "amber"), (.012, .043, "amber"), (0, .045, "amber")], 12, "paint", crease=40); return b
@part
def taillight():
    """组合尾灯：三格，带护栏"""
    b = B(56); b.box((0, .024, 0), (.185, .048, .085), "paint", .005)
    for x, m in ((-.056, "red"), (0, "amber"), (.056, "red")): b.lathe([(.024, .048), (.024, .055, "dark"), (.021, .055, "dark"), (.018, .066, m), (0, .070, m)], 12, "dark", (x, 0, 0), None, 40)
    for z in (-.026, .026): b.tube([(-.105, 0, z), (-.105, .082, z), (.105, .082, z), (.105, 0, z)], .005, 6, "paint")
    return b
@part
def reflector(): b = B(57); b.box((0, .004, 0), (.105, .008, .050), "paint", .002); b.box((0, .010, 0), (.092, .005, .038), "red", .001); return b
@part
def horn(): b = B(58); b.lathe([(.022, 0), (.022, .05), (.030, .075), (.052, .105), (.055, .108, "edge"), (.050, .106, "dark"), (.018, .060, "dark"), (0, .060, "dark")], 14, "dark", (-.02, .060, 0), frame(X)); b.box((-.01, .020, 0), (.05, .040, .03), "paint", .003); return b
@part
def antbase():
    """天线座：法兰、弹簧、绝缘子"""
    b = B(59); b.lathe([(.060, 0), (.060, .010), (.050, .014, "edge"), (.040, .014), (.034, .050), (.030, .055, "black"), (.030, .075, "black"), (.018, .080, "black"), (.016, .082, "dark"), (.016, .150, "dark"), (.011, .158, "steel"), (.009, .200, "steel"), (0, .200, "steel")], 14, "paint", crease=30)
    for i in range(6): a = i*np.pi/3; b.small((.049*math.cos(a), .012, .049*math.sin(a)), r=.007, h=.005)
    b.tube([(.021*math.cos(t), .082+.0660*t/(10*np.pi), .021*math.sin(t)) for t in np.linspace(0, 10*np.pi, 41)], .0042, 4, "steel"); return b
@part
def lwr():
    """激光告警探头：斜切小盒，三面小窗"""
    b = B(60); b.lathe([(.055, 0), (.055, .012), (.040, .016, "edge"), (.034, .016), (.034, .045)], 12, "paint", crease=30); o = [(-.062, -.045), (0, -.075), (.062, -.045), (.062, .045), (-.062, .045)]; b.prism(o, .075, "paint", .004, (0, .045, 0))
    for sg in (-1, 1): n = U([sg*.030, 0, -.062]); m = np.array([sg*.031, .085, -.060])+n*.001; b.box(m, (.044, .004, .034), "glass", .001, frame(n, np.cross(Y, n)))
    b.box((0, .124, .010), (.070, .008, .060), "paint", .002); return b
@part
def gps():
    b = B(61); b.lathe([(.040, 0), (.040, .006), (.012, .010), (.012, .050), (.046, .055, "black"), (.050, .070, "black"), (.040, .090, "black"), (0, .098, "black")], 16, "paint", crease=35); return b
# ================================================================ 盖子、铰链、箱盒
@part
def hinge():
    b = B(71)
    for sg in (-1, 1): b.box((0, .005, sg*.036), (.125, .010, .052), "paint", .002, skip="d")
    b.cyl((-.066, .014, 0), X, .0105, .132, 8, "paint", .001)
    for sx in (-1, 1):
        for sz in (-1, 1): b.small((sx*.040, .010, sz*.040), r=.008, h=.006)
    return b
@part
def latch():
    """压紧扣：扳把 + 钩"""
    b = B(72); b.box((0, .004, -.028), (.045, .008, .040), "paint", .002); b.box((0, .004, .046), (.040, .008, .030), "paint", .002); b.cyl((-.020, .014, -.012), X, .007, .040, 8, "steel"); b.box((0, .017, -.028), (.026, .005, .055), "steel", .001, rot(X, 6)); b.tube([(-.013, .015, -.010), (-.013, .015, .046), (.013, .015, .046), (.013, .015, -.010)], .0032, 6, "steel"); b.box((0, .014, .050), (.030, .014, .010), "paint", .002); return b
@part
def padlock(): b = B(73); b.box((0, .010, .012), (.036, .018, .032), "brass", .003); b.tube(arc((0, .010, -.004), X, -Z, .0125, 0, 180, 8), .0032, 6, "steel"); return b
@part
def fillercap():
    """加油口盖：滚花边、扳把、链子"""
    b = B(74); b.lathe([(.088, 0), (.088, .012), (.080, .016, "edge"), (.070, .016), (.070, .034), (.064, .040, "edge"), (0, .043)], 18, "paint", crease=30); b.box((0, .050, 0), (.108, .016, .018), "paint", .004)
    for i in range(6): a = i*np.pi/3+.3; b.bolt((.079*math.cos(a), .014, .079*math.sin(a)), af=.012, h=.005, washer=False)
    P = [(.045, .048, .010), (.075, .030, .050), (.095, .006, .085), (.110, .004, .115)]; b.tube(P, .0035, 5, "steel"); b.lathe([(.010, 0), (.010, .010), (0, .010)], 8, "steel", (.112, 0, .118)); return b
@part
def vent():
    """蘑菇形通风口"""
    b = B(75); b.lathe([(.095, 0), (.095, .010), (.080, .014, "edge"), (.066, .014), (.066, .040, "grille"), (.100, .044, "dark"), (.106, .052), (.098, .066), (.060, .078), (0, .082)], 18, "paint", crease=30)
    for i in range(8): a = i*np.pi/4; b.bolt((.086*math.cos(a), .011, .086*math.sin(a)), af=.012, h=.005, washer=False)
    return b
@part
def roundplate():
    """圆检修盖：一圈螺栓"""
    b = B(76); b.lathe([(.130, 0), (.130, .009), (.127, .012, "edge"), (0, .012)], 22, "paint", crease=30)
    for i in range(8): a = i*np.pi/4; b.bolt((.112*math.cos(a), .012, .112*math.sin(a)), af=.017, h=.007)
    b.tube([(-.030, .012, 0), (-.030, .028, 0), (.030, .028, 0), (.030, .012, 0)], .005, 6, "paint"); return b
def _plate(w, d, nx, nz, seed, t=.010, af=.017):
    b = B(seed); b.box((0, t/2, 0), (w, t, d), "paint", .0025, skip="d"); m = .022
    for x in np.linspace(-w/2+m, w/2-m, nx):
        for z in (-d/2+m, d/2-m): b.bolt((x, t, z), af=af, h=.007)
    for z in np.linspace(-d/2+m, d/2-m, nz)[1:-1]:
        for x in (-w/2+m, w/2-m): b.bolt((x, t, z), af=af, h=.007)
    return b
@part
def plate30(): return _plate(.30, .20, 4, 3, 77)
@part
def plate50(): return _plate(.50, .34, 5, 4, 78)
@part
def plug():
    """放油 / 检查螺塞"""
    b = B(79); b.lathe([(.040, 0), (.040, .006), (.036, .009, "edge"), (.026, .009), (.026, .018), (.023, .021, "edge"), (0, .021)], 14, "paint", crease=30); b.box((0, .024, 0), (.018, .012, .018), "paint", .002); return b
def _case(w, h, d, seed, mat="paint", lat=2):
    """带盖的小箱：盖沿、铰链、压扣、把手、底下两条垫"""
    b = B(seed); b.box((0, h*.5, 0), (w, h, d), mat, .004); b.box((0, h*.80, 0), (w+.010, h*.05, d+.010), mat, .002); b.box((0, h+.002, 0), (w+.008, .006, d+.008), mat, .003)
    for x in np.linspace(-w*.30, w*.30, lat): b.box((x, h*.74, -d/2-.006), (.030, h*.22, .010), "steel", .002); b.cyl((x-.018, h*.83, -d/2-.009), X, .005, .036, 7, "steel"); b.cyl((x-.028, h*.82, d/2+.006), X, .007, .056, 8, mat)
    for sg in (-1, 1): g = _grab(.10, .035, .005, seed+3); b.add(g, (sg*w/2, h*.55, 0), frame([sg, 0, 0], Z))
    return b
@part
def case40(): return _case(.42, .20, .22, 81)
@part
def case70(): return _case(.72, .24, .28, 82)
@part
def case100(): return _case(1.02, .28, .34, 83, lat=3)
@part
def firstaid():
    b = _case(.26, .15, .13, 84, lat=1); return b
@part
def phonebox():
    """车尾的步兵电话盒"""
    b = B(85); b.box((0, .055, 0), (.20, .11, .26), "paint", .005); b.box((0, .112, -.010), (.206, .008, .235), "paint", .003); b.cyl((-.085, .112, -.128), X, .008, .17, 8, "paint"); b.box((0, .118, .100), (.030, .010, .045), "steel", .002); b.add(_grab(.10, .03, .005, 86), (0, .116, .02)); return b
@part
def ammobox():
    """12.7 毫米弹药箱"""
    b = B(87); b.box((0, .085, 0), (.34, .17, .165), "canvas" if 0 else "paint", .005); b.box((0, .176, 0), (.350, .014, .175), "paint", .003); b.tube([(-.07, .183, 0), (-.06, .205, 0), (.06, .205, 0), (.07, .183, 0)], .005, 6, "steel"); b.box((.176, .120, 0), (.008, .085, .040), "steel", .002)
    for y in (.045, .125): b.box((0, y, 0), (.346, .010, .171), "paint", .002)
    return b
@part
def jerrycan():
    """20 升油桶：压出来的 X 筋、三道提手、压盖"""
    b = B(88); w, h, d = .345, .465, .165; b.box((0, h/2, 0), (w, h, d), "paint", .022)
    for sg in (-1, 1):
        for a in (-1, 1): p, q = np.array([-w*.36, h*.18 if a > 0 else h*.76, sg*(d/2+.001)]), np.array([w*.36, h*.76 if a > 0 else h*.18, sg*(d/2+.001)]); dd = q-p; b.box((p+q)/2, (np.linalg.norm(dd), .008, .022), "paint", .003, frame([0, 0, sg], dd))
    for z in (-.050, 0, .050): b.tube([(-.095, h-.004, z), (-.085, h+.038, z), (.055, h+.038, z), (.065, h-.004, z)], .0085, 7, "paint")
    b.cyl((.125, h-.012, 0), U([.35, 1, 0]), .030, .040, 12, "paint"); b.box((.140, h+.038, 0), (.070, .010, .030), "steel", .002, rot(Z, -20)); b.box((0, h*.47, d/2+.004), (w+.004, .004, .002), "weld", 0); return b
# ================================================================ 帆布、捆扎
def _roll(L, r, mat, seed, straps=(-.3, .3), n=16, lump=.05):
    """一卷东西：两头看得见一圈圈的卷，带子勒出凹"""
    b = B(seed); q = np.random.RandomState(seed); m = 15; xs = np.linspace(-L/2, L/2, m); rr = [r*(1+lump*q.randn()*.6) for _ in xs]
    for i, x in enumerate(xs):
        for t in straps:
            if abs(x-t*L) < L/m*.75: rr[i] = r*.90
    a = np.arange(n)*2*np.pi/n; ph = q.rand(n)*6; Rg = []; g = b.sm()
    for x, k in zip(xs, rr): Rg.append([np.array([x, r*.92+k*math.cos(t)*(1+lump*.5*math.sin(3*t+x*9)), k*1.04*math.sin(t)*(1+lump*.5*math.sin(2*t+ph[0]+x*7))]) for t in a])
    for R_ in Rg:
        for p in R_: p[1] = max(p[1], .002)
    w, h = REG[mat][2:]; dv = min(h-4, 2000*np.pi*r)/n
    for i in range(m-1):
        l = (xs[i+1]-xs[i])*1000; u0 = 2+(i*l) % max(w-4-l, 1)
        for j in range(n): j1 = (j+1) % n; b.poly([Rg[i][j], Rg[i+1][j], Rg[i+1][j1], Rg[i][j1]], mat, [(u0, 2+j*dv), (u0+l, 2+j*dv), (u0+l, 2+(j+1)*dv), (u0, 2+(j+1)*dv)], g)
    for e_, sg in ((0, -1), (m-1, 1)):      # 两头：一圈圈往里缩的卷
        x = xs[e_]; prev = Rg[e_]
        for k in (.80, .56, .30, 0): c = np.array([x+sg*(.006 if int(k*10) % 2 else -.012), r*.92, 0]); cur = [c+(p-[x, r*.92, 0])*k*np.array([0, 1, 1]) if k else c for p in Rg[e_]]; [b.poly([prev[j], prev[(j+1) % n], cur[(j+1) % n], cur[j]][::1 if sg < 0 else -1] if k else ([prev[j], prev[(j+1) % n], c] if sg < 0 else [c, prev[(j+1) % n], prev[j]]), mat, None) for j in range(n)]; prev = cur
    for t in straps:
        x = t*L; P = [np.array([x, r*.92+r*.935*math.cos(v), r*.965*math.sin(v)]) for v in a]; P = [np.array([p[0], max(p[1], .001), p[2]]) for p in P]; g2 = b.sm(); ww = .020
        for j in range(n): p, q_ = P[j], P[(j+1) % n]; b.poly([p-[ww, 0, 0], p+[ww, 0, 0], q_+[ww, 0, 0], q_-[ww, 0, 0]], "strap", [(20+j*28, 2), (20+j*28, 45), (48+j*28, 45), (48+j*28, 2)], g2)
        b.box((x, r*1.86, 0), (.050, .008, .034), "steel", .002)
    return b
@part
def tarp(): return _roll(1.25, .115, "canvas", 91)
@part
def tarpk(): return _roll(1.10, .105, "khaki", 92, (-.32, 0, .32))
@part
def netroll(): return _roll(1.05, .135, "net", 93, (-.28, .28), 14, .10)
@part
def bedroll(): return _roll(.62, .085, "khaki", 94, (-.27, .27))
def _sack(L, h, d, mat, seed, straps=True):
    """帆布包：鼓鼓囊囊的，角是圆的"""
    b = B(seed); q = np.random.RandomState(seed); m, n = 11, 14; g = b.sm(); Rg = []; w_, h_ = REG[mat][2:]
    for i in range(m):
        t = i/(m-1)*2-1; k = (1-abs(t)**3.2)**.5 if abs(t) < 1 else 0; k = max(k, .30); R_ = []
        for j in range(n): a = 2*np.pi*j/n; ca, sa = math.cos(a), math.sin(a); sup = (abs(ca)**2.8+abs(sa)**2.8)**(-1/2.8); R_.append(np.array([t*L/2, max(.002, h/2+h/2*k*ca*sup*(1+.07*q.randn())), d/2*k*sa*sup*(1+.06*q.randn())]))
        Rg.append(R_)
    dv = min(h_-4, 2000*(h+d))/n
    for i in range(m-1):
        l = L/(m-1)*1000; u0 = 2+(i*l) % max(w_-4-l, 1)
        for j in range(n): j1 = (j+1) % n; b.poly([Rg[i][j], Rg[i+1][j], Rg[i+1][j1], Rg[i][j1]], mat, [(u0, 2+j*dv), (u0+l, 2+j*dv), (u0+l, 2+(j+1)*dv), (u0, 2+(j+1)*dv)], g)
    b.poly(Rg[0], mat); b.poly(Rg[-1][::-1], mat)
    if straps:
        for x in (-L*.22, L*.22): i = int((x/L+.5)*(m-1)); P = [p*[0, 1, 1]+[x, 0, 0]+U([0, p[1]-h/2, p[2]])*.004 for p in Rg[i]]; g2 = b.sm(); [b.poly([P[j]-[.018, 0, 0], P[j]+[.018, 0, 0], P[(j+1) % n]+[.018, 0, 0], P[(j+1) % n]-[.018, 0, 0]], "strap", [(20+j*34, 2), (20+j*34, 45), (54+j*34, 45), (54+j*34, 2)], g2) for j in range(n)]; b.box((x, h*1.0, -d*.12), (.044, .008, .030), "steel", .002)
    return b
@part
def duffel(): return _sack(.78, .30, .34, "canvas", 95)
@part
def rucksack(): return _sack(.52, .26, .36, "khaki", 96)
@part
def sandbag(): return _sack(.55, .15, .30, "khaki", 97, False)
@part
def crate():
    """木弹药箱：木条、铁包角、绳把手"""
    b = B(98); w, h, d = .82, .20, .34; b.box((0, h/2, 0), (w, h, d), "wood", .003)
    for x in (-w*.36, w*.36): b.box((x, h/2, 0), (.060, h+.016, d+.016), "wood", .003)
    for sx in (-1, 1): b.tube([(sx*(w/2+.002), h*.62, -.07), (sx*(w/2+.045), h*.50, -.03), (sx*(w/2+.045), h*.50, .03), (sx*(w/2+.002), h*.62, .07)], .010, 7, "rope")
    for x in (-w*.18, w*.18): b.box((x, h*.80, -d/2-.006), (.034, .060, .010), "steel", .002)
    return b
@part
def log():
    """自救圆木"""
    b = B(99); q = np.random.RandomState(3); P = [(x, .115+.004*q.randn(), .004*q.randn()) for x in np.linspace(-1.35, 1.35, 9)]; b.tube(P, .110, 14, "bark", r2=[.104, .110, .113, .110, .108, .111, .109, .106, .100]); return b
@part
def logstrap():
    """勒圆木、油桶的钢带，带拉紧扣"""
    b = B(100); r = .116; g = b.sm(); a = np.linspace(-.62*np.pi, .62*np.pi, 17); P = [np.array([0, .115+r*math.cos(t), r*math.sin(t)]) for t in a]
    for p, q in zip(P[:-1], P[1:]): b.poly([p-[.022, 0, 0], p+[.022, 0, 0], q+[.022, 0, 0], q-[.022, 0, 0]], "steel", None, g)
    for sg in (-1, 1): b.box((0, .010, sg*.105), (.060, .020, .060), "paint", .003); b.bolt((0, .020, sg*.112), af=.022, h=.010)
    b.box((0, .115+r+.010, 0), (.036, .018, .060), "steel", .003); b.bolt((0, .115+r+.018, .012), af=.019, h=.010, mat="steel"); return b
# ================================================================ 杂项
@part
def mudflap():
    """挡泥胶皮：上沿一条压铁"""
    b = B(111); b.box((0, .007, .16), (.46, .014, .32), "rubber", .003); b.box((0, .017, .024), (.46, .007, .045), "paint", .002)
    for x in np.linspace(-.20, .20, 6): b.small((x, .020, .024), r=.010, h=.007)
    return b
@part
def wiper(): b = B(112); b.cyl((0, 0, 0), Y, .012, .022, 8, "black"); b.box((.070, .020, 0), (.15, .005, .010), "black", .001); b.box((.13, .012, 0), (.006, .010, .15), "black", .001); return b
@part
def conduitclip(): b = B(113); b.band([(0, .003, .030), (0, .004, .014)]+arc((0, .010, 0), Z, Y, .0125, 20, 160, 5)+[(0, .004, -.014), (0, .003, -.030)], .018, .003); b.small((0, .003, .023), r=.006, h=.004); return b
@part
def junction():
    """接线盒，出两个插头"""
    b = B(114); b.box((0, .022, 0), (.11, .044, .08), "paint", .003); b.box((0, .046, 0), (.114, .005, .084), "paint", .002)
    for sx in (-1, 1):
        for sz in (-1, 1): b.bolt((sx*.045, .048, sz*.031), af=.010, h=.004, washer=False)
        b.lathe([(.013, 0), (.013, .012), (.016, .014, "steel"), (.016, .034, "steel"), (.010, .040, "black"), (.009, .056, "black")], 10, "paint", (sx*.055, .022, 0), frame([sx, 0, 0]), 30)
    return b
@part
def exhaust():
    """排气口：扁方管加百叶"""
    b = B(115); b.box((0, .040, 0), (.52, .080, .17), "rust", .006)
    for z in np.linspace(-.055, .055, 5): b.box((0, .088, z), (.47, .004, .026), "rust", .001, rot(X, 35))
    return b
@part
def grillpanel():
    """发动机进气滤网：框 + 编织网 + 压条"""
    b = B(116); w, d = .62, .40; b.box((0, .005, 0), (w-.03, .006, d-.03), "grille", 0)
    for sg in (-1, 1): b.box((0, .009, sg*(d/2-.012)), (w, .018, .024), "paint", .003); b.box((sg*(w/2-.012), .009, 0), (.024, .018, d-.040), "paint", .003)
    b.box((0, .012, 0), (.018, .014, d-.04), "paint", .002)
    for x in np.linspace(-w/2+.03, w/2-.03, 6):
        for sg in (-1, 1): b.bolt((x, .018, sg*(d/2-.012)), af=.013, h=.005, washer=False)
    return b
@part
def louvers():
    """散热百叶：一排斜片"""
    b = B(117); w, d = .60, .40; b.box((0, .002, 0), (w-.02, .003, d-.02), "dark", 0)
    for sg in (-1, 1): b.box((0, .012, sg*(d/2-.010)), (w, .024, .020), "paint", .003); b.box((sg*(w/2-.010), .012, 0), (.020, .024, d-.036), "paint", .003)
    for z in np.linspace(-d/2+.040, d/2-.040, 9): b.box((0, .013, z), (w-.040, .0045, .034), "paint", .001, rot(X, 38))
    return b
@part
def wirecut():
    """割铁丝网的立杆（开窗驾驶时护着人）"""
    b = B(118); b.box((0, .008, 0), (.09, .016, .07), "paint", .003); b.box((0, .30, 0), (.012, .58, .036), "paint", .003); b.box((0, .575, -.030), (.012, .060, .050), "steel", .003, rot(X, 40)); return b
# ================================================================ 第二批：天线、备用履带板、桶、口粮箱……
@part
def boltlo(): 
    """成排用的小螺栓头：面少"""
    b = B(130); r = .0105; a = np.arange(6)*np.pi/3+.3; T = lambda k, y: [np.array([r*k*math.cos(t), y, -r*k*math.sin(t)]) for t in a]; lo, up = T(1.12, 0), T(.94, .0075)
    for i in range(6): j = (i+1) % 6; b.poly([lo[i], lo[j], up[j], up[i]], "edge", [(20+i*9, 5), (28+i*9, 5), (28+i*9, 13), (20+i*9, 13)])
    b.poly(up, "paint"); return b
@part
def boltbig():
    """大号的，低面"""
    b = B(131); r = .019; a = np.arange(6)*np.pi/3+.1; T = lambda k, y: [np.array([r*k*math.cos(t), y, -r*k*math.sin(t)]) for t in a]; b.lathe([(r*1.45, 0), (r*1.40, .003), (r*.9, .003)], 8, "paint"); lo, up = T(1.0, .003), T(.92, .016)
    for i in range(6): j = (i+1) % 6; b.poly([lo[i], lo[j], up[j], up[i]], "edge", [(20+i*9, 5), (28+i*9, 5), (28+i*9, 13), (20+i*9, 13)])
    b.poly(up, "paint"); return b
@part
def whip():
    """鞭状天线：连天线座"""
    b = K["antbase"](); P = [(0, .19, 0), (.004, .9, .003), (.02, 1.7, .012), (.06, 2.75, .035)]; b.tube(P, .0062, 5, "black", r2=[.0062, .0052, .0040, .0024]); b.lathe([(.009, .19), (.009, .235), (0, .24)], 6, "steel"); return b
@part
def whips():
    b = K["antbase"](); b.tube([(0, .19, 0), (.003, .7, 0), (.015, 1.45, .01)], .0058, 5, "black", r2=[.0058, .0045, .0028]); return b
def _shoe(seed): return B(seed)
@part
def shoe_us():
    """美式双销履带板（T157 / T158）：两块八角胶垫、端联器、中间诱导齿"""
    b = B(141); w, l = .56, .152
    for z in (-.042, .042): b.cyl((-w/2, .030, z), X, .0225, w, 9, "steel")
    b.box((0, .030, 0), (w*.94, .034, .075), "dark", .004)
    for sx in (-1, 1): o = [(-.105, -.052), (-.075, -.070), (.075, -.070), (.105, -.052), (.105, .052), (.075, .070), (-.075, .070), (-.105, .052)]; b.prism(o, .032, "rubber", .006, (sx*.140, .042, 0)); b.box((sx*(w/2+.012), .030, 0), (.040, .056, .135), "steel", .010)
    b.prism([(-.022, -.055), (.022, -.055), (.014, .055), (-.014, .055)], .050, "steel", .004, (0, -.052, 0), rot(X, 0)); return b
@part
def shoe_ru():
    """苏式单销 / 双销钢履带板：横筋、销耳、诱导齿"""
    b = B(142); w = .56; b.box((0, .020, 0), (w, .020, .118), "steel", .003)
    for z in (-.064, .064):
        for i in range(7): x = -w/2+.04+i*(w-.08)/6; b.cyl((x-.026, .020, z*(1 if i % 2 else .98)), X, .019, .052, 8, "steel")
    for sx in (-1, 1): b.box((sx*.165, .040, 0), (.170, .022, .020), "steel", .004); b.box((sx*.165, .036, .036), (.150, .014, .014), "steel", .003); b.box((sx*.165, .036, -.036), (.150, .014, .014), "steel", .003)
    b.prism([(-.020, -.045), (.020, -.045), (.012, .045), (-.012, .045)], .055, "steel", .004, (0, -.045, 0)); return b
@part
def shoe_de():
    """西德迪尔 570 履带板：两排胶块"""
    b = B(143); w = .60
    for z in (-.045, .045): b.cyl((-w/2, .028, z), X, .021, w, 9, "steel")
    b.box((0, .028, 0), (w*.92, .030, .150), "dark", .004)
    for sx in (-1, 1):
        for z in (-.042, .042): b.box((sx*.155, .052, z), (.215, .030, .062), "rubber", .006)
        b.box((sx*(w/2+.010), .028, 0), (.034, .050, .130), "steel", .008)
    b.box((0, .010, 0), (.050, .060, .080), "steel", .006); return b
@part
def shoe_t34():
    """T-34 的 500 毫米华夫履带板"""
    b = B(144); w, l = .50, .165; b.box((0, .016, 0), (w, .016, l), "steel", .003)
    for x in np.linspace(-w/2+.03, w/2-.03, 8): b.box((x, .031, 0), (.013, .016, l-.02), "steel", .002)
    for z in (-.048, 0, .048): b.box((0, .031, z), (w-.03, .014, .013), "steel", .002)
    for i in range(5):
        for sz in (-1, 1): b.cyl((-w/2+.035+i*.095+(.045 if sz > 0 else 0), .014, sz*(l/2+.004)), X, .014, .042, 7, "steel")
    return b
@part
def shoe_pz():
    """德国二战履带板：中间镂空、防滑筋"""
    b = B(145); w, l = .40, .125
    for sx in (-1, 1): b.box((sx*.135, .018, 0), (.125, .020, l), "steel", .004); b.box((sx*.135, .036, 0), (.120, .018, .016), "steel", .003)
    b.box((0, .018, -.038), (.15, .020, .040), "steel", .003); b.box((0, .018, .044), (.15, .020, .030), "steel", .003); b.prism([(-.016, -.045), (.016, -.045), (.010, .030), (-.010, .030)], .060, "steel", .003, (0, .024, 0))
    for sz in (-1, 1): b.cyl((-w/2+.01, .018, sz*(l/2+.006)), X, .0125, w-.02, 8, "steel")
    return b
@part
def watercan():
    """塑料水桶：横筋、把手"""
    b = B(146); w, h, d = .33, .44, .17; b.box((0, h/2, 0), (w, h, d), "paint", .028, edge="paint")
    for y in (.10, .17, .24, .31): b.box((0, y, 0), (w+.006, .012, d+.006), "paint", .004, edge="paint")
    b.tube([(-.10, h-.01, 0), (-.095, h+.045, 0), (.045, h+.045, 0), (.055, h-.01, 0)], .014, 7, "paint"); b.cyl((.115, h-.02, 0), Y, .038, .045, 12, "black"); return b
@part
def mrebox():
    """口粮纸箱"""
    b = B(147); b.box((0, .115, 0), (.40, .23, .25), "paint", .004, edge="paint"); b.box((0, .232, 0), (.40, .002, .050), "khaki", 0); b.box((0, .115, -.1262), (.16, .07, .001), "black", 0); return b
@part
def cippanel():
    """敌我识别板：一排斜百叶"""
    b = B(148); w, h = .46, .34; b.box((0, .010, 0), (w, .020, h), "paint", .003)
    for z in np.linspace(-h/2+.035, h/2-.035, 6): b.box((0, .030, z), (w-.03, .006, .058), "paint", .002, rot(X, 32))
    for sx in (-1, 1): b.box((sx*(w/2-.006), .026, 0), (.012, .034, h), "paint", .002)
    return b
@part
def mirror():
    b = B(149); b.tube([(0, 0, 0), (0, .10, 0), (.06, .20, 0), (.10, .22, 0)], .008, 7, "black"); b.box((.16, .24, 0), (.18, .26, .035), "black", .008); b.box((.16, .24, .0185), (.155, .235, .002), "clear", 0); return b
@part
def windsensor():
    """横风传感器：细杆顶上一个小头"""
    b = B(150); b.lathe([(.045, 0), (.045, .010), (.022, .016, "edge"), (.018, .06), (.012, .07), (.012, .46), (.020, .47, "black"), (.026, .53, "black"), (.020, .56, "black"), (0, .565, "black")], 10, "paint", crease=30); b.box((.0, .43, 0), (.05, .03, .03), "black", .004); return b
@part
def chainlen():
    """一截铁链"""
    b = B(151)
    for i in range(9):
        c = np.array([(i-4)*.052, .012, 0]); q = arc(c+[.013, 0, 0], X, (Y if i % 2 else Z), .012, -90, 90, 5)+arc(c-[.013, 0, 0], -X, -(Y if i % 2 else Z), .012, -90, 90, 5); b.tube(q, .0042, 5, "steel", closed=True)
    return b
@part
def lens():
    """光学头的镜子：座圈、镀膜玻璃"""
    b = B(152); b.lathe([(.070, 0), (.070, .022), (.064, .028, "edge"), (.056, .028), (.053, .010, "dark"), (0, .012, "glass")], 20, "paint", crease=30)
    for i in range(8): a = i*np.pi/4+.2; b.bolt((.0625*math.cos(a), .025, .0625*math.sin(a)), af=.007, h=.004, washer=False)
    return b
@part
def sighthood():
    """潜望式瞄准镜的装甲罩：前脸两扇带把手的护盖"""
    b = B(153); b.box((0, .085, 0), (.34, .17, .26), "paint", .008); b.box((0, .176, .005), (.36, .012, .29), "paint", .004)
    for sx in (-1, 1): b.box((sx*.082, .085, -.134), (.150, .135, .010), "paint", .003); b.tube([(sx*.082-.03, .085, -.139), (sx*.082-.03, .085, -.160), (sx*.082+.03, .085, -.160), (sx*.082+.03, .085, -.139)], .004, 6, "steel"); b.cyl((sx*.160, .03, -.140), Y, .007, .11, 8, "paint")
    for sx in (-1, 1):
        for z in (-.10, .10): b.bolt((sx*.150, .182, z), af=.014, h=.006, washer=False)
    return b
@part
def wingcan():
    """油桶架：钢带"""
    b = B(154); b.box((0, .006, 0), (.40, .012, .20), "paint", .002)
    for sx in (-1, 1): b.box((sx*.198, .06, 0), (.006, .12, .19), "paint", .001)
    b.box((0, .06, -.098), (.40, .03, .005), "paint", .001); b.box((0, .06, .098), (.40, .03, .005), "paint", .001); return b
@part
def snorkel():
    """潜渡用的通气筒：横绑在炮塔后面"""
    b = B(160); r = .100; b.lathe([(r*.86, -.92, "dark"), (r*.86, -.95, "dark"), (r, -.95), (r+.012, -.94), (r+.012, -.90), (r, -.89), (r, -.30), (r+.008, -.29), (r+.008, -.26), (r, -.25), (r, .30), (r+.008, .31), (r+.008, .34), (r, .35), (r, .88), (r+.014, .89), (r+.014, .95), (r*.5, .955), (0, .955)], 18, "paint", (0, .125, 0), frame(X), 34)
    for x in (-.55, .55):
        P = [np.array([x, .125+(r+.004)*math.cos(t), (r+.004)*math.sin(t)]) for t in np.linspace(-.85*np.pi, .85*np.pi, 15)]
        for p, q in zip(P[:-1], P[1:]): b.box((p+q)/2, (.040, .004, np.linalg.norm(q-p)+.003), "steel", .0008, frame(np.cross(q-p, X), X))
        b.box((x, .012, 0), (.060, .024, .11), "paint", .003); b.box((x, .235, 0), (.030, .020, .045), "steel", .003)
    return b
@part
def meshfloor():
    """储物筐底：编织网加角钢边"""
    b = B(161); w, d = .64, .32; b.box((0, .004, 0), (w-.02, .004, d-.02), "grille", 0)
    for sg in (-1, 1): b.box((0, .006, sg*(d/2-.008)), (w, .014, .016), "paint", .002); b.box((sg*(w/2-.008), .006, 0), (.016, .014, d-.03), "paint", .002)
    return b
@part
def helmet():
    """坦克帽 / 头盔挂在筐边"""
    b = B(162); b.lathe([(.118, 0), (.128, .02), (.124, .07), (.100, .115), (.055, .140), (0, .147)], 16, "canvas", crease=60); b.box((0, .03, -.118), (.12, .04, .03), "canvas", .01); return b
@part
def fueldrum():
    """二百升油桶：滚筋、桶盖"""
    b = B(163); r = .285; L = .44; b.lathe([(0, -L+.02), (r-.02, -L+.02), (r-.015, -L), (r, -L), (r, -L*.36), (r+.014, -L*.33), (r, -L*.30), (r, L*.30), (r+.014, L*.33), (r, L*.36), (r, L), (r-.015, L), (r-.02, L-.02), (0, L-.02)], 22, "paint", (0, r, 0), frame(X), 34); b.cyl((L-.02, r+.18, .06), X, .032, .018, 10, "paint"); b.cyl((L-.02, r-.10, -.14), X, .018, .014, 8, "steel"); return b
@part
def sidelamp():
    """车首的灯组：两只灯共一个护栏"""
    b = B(164); b.box((0, .006, 0), (.34, .012, .15), "paint", .003)
    for x, r in ((-.080, .070), (.085, .055)): b.lathe([(0, -.070), (r*.62, -.062), (r*.95, -.03), (r, .012), (r*.96, .020, "edge"), (r*.88, .020), (r*.86, .008, "steel")], 16, "paint", (x, .012+r+.012, 0), frame(-Z), 34); b.lathe([(r*.87, .008, "clear"), (r*.5, .016, "clear"), (0, .018, "clear")], 16, "clear", (x, .012+r+.012, 0), frame(-Z), 60)
    for x in (-.165, .165): b.tube([(x, .012, .070), (x, .185, .050), (x, .195, -.05), (x, .012, -.095)], .0068, 6, "paint")
    for y, z in ((.192, -.045), (.100, -.074)): b.tube([(-.165, y, z), (.165, y, z)], .0062, 6, "paint")
    b.tube([(0, .195, .0), (0, .192, -.045), (0, .012, -.095)], .0060, 6, "paint"); return b
_mesh = {}
def get(k):
    """零件 → (P, N, UV, 漆面?)"""
    if k not in _mesh: _mesh[k] = K[k]().mesh()
    return _mesh[k]
if __name__ == "__main__":
    t = {k: get(k) for k in K}; print(len(t), "种，", sum(len(v[0]) for v in t.values()), "面；最多", sorted(((len(v[0]), k) for k, v in t.items()), reverse=True)[:8])
