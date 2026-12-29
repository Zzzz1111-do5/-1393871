"""态势图镜头：车里那块显示屏的近景。底图是同一块地形的晕渲 + 等高线 + 方格，上面的标号按 battle.py 的真实位置画。
fx2.py 遇到带 map 的镜头就转到这里，直接出成片帧。"""
import os, math, time, numpy as np, cv2
import battle as B, shots2
from battle import UN, sm
from world import shade, yc
F = os.environ["FILM"]; X0, X1, Y0, Y1 = -2300.0, 1700.0, -1700.0, 3700.0; S_ = 1.0; FPS = 24.0; FONT = "/usr/share/fonts/truetype/jetbrains-mono/JetBrainsMono-Medium.ttf"
BLUE = (0.12, 0.40, 0.90); RED = (0.88, 0.11, 0.08); INK = (0.04, 0.045, 0.05); ROUTE = (0.10, 0.36, 0.86)
ss = lambda x, a, b: (lambda t: t*t*(3-2*t))(np.clip((np.asarray(x, np.float32)-a)/(b-a), 0, 1))
def px(p): return np.array([(p[0]-X0)*S_, (Y1-p[1])*S_])
_b = []
def base():
    """晕渲底图压成冷灰的卫片调子，加等高线和方格；0～255"""
    if _b: return _b[0]
    q = F+"/assets/map_base.png"
    if not os.path.exists(q):
        W = int((X1-X0)*S_); H = int((Y1-Y0)*S_); im, z = shade(B.land(), X0, X1, Y0, Y1, W); im = np.asarray(im, np.float32); im = im/255 if im.max() > 1.5 else im; im = cv2.resize(im, (W, H)); z = cv2.resize(z.astype(np.float32), (W, H)); g = im@np.array([0.3, 0.59, 0.11], np.float32); g = np.clip((g-0.30)/0.62, 0, 1)**1.25; tone = np.stack([0.10+0.76*g, 0.11+0.755*g, 0.115+0.70*g], -1); im = tone*0.72+np.clip((im-0.25)*1.25, 0, 1)*0.28
        zs = cv2.GaussianBlur(z, (0, 0), 2.4); gy, gx = np.gradient(zs); gm = np.sqrt(gx*gx+gy*gy)+1e-4
        for st, w, a_ in ((5.0, 0.55, 0.26), (25.0, 0.95, 0.42)): d = np.abs(((zs/st+0.5) % 1.0)-0.5)*st/gm; k = np.clip(1.15-d/w, 0, 1)*a_*np.clip((gm-0.002)/0.006, 0, 1); im = im*(1-k[..., None])+np.array([0.10, 0.075, 0.05], np.float32)*k[..., None]
        for v in range(-2000, 4000, 500):
            a_ = 0.50 if v % 1000 == 0 else 0.20
            if X0 < v < X1: x = int((v-X0)*S_); im[:, x:x+2] = im[:, x:x+2]*(1-a_)+0.07*a_
            if Y0 < v < Y1: y = int((Y1-v)*S_); im[y:y+2] = im[y:y+2]*(1-a_)+0.07*a_
        cv2.imwrite(q, (np.clip(im, 0, 1)[..., ::-1]*255+0.5).astype(np.uint8))
    _b.append(cv2.imread(q)[..., ::-1].copy()); return _b[0]
RT = lambda Q: np.stack([np.asarray(Q, float)[:, 1], -np.asarray(Q, float)[:, 0]], 1)      # 从东边往西看这张图：看图的人的右边是北，下边是东
C8 = lambda c: tuple(float(v)*255 for v in c)
class Lay:
    """贴在底图上的标号层：抗锯齿线、半透明填色"""
    def __init__(s, im): s.im = im
    def poly(s, P, col, w=0.0, fill=None, closed=True):
        P = np.asarray(P, float); q = (P*16).astype(np.int32).reshape(-1, 1, 2)
        if fill is not None:
            x0, y0 = np.floor(np.min(P, 0)).astype(int)-3; x1, y1 = np.ceil(np.max(P, 0)).astype(int)+4; x0, y0 = max(x0, 0), max(y0, 0); r = s.im[y0:y1, x0:x1]
            if r.size: m = np.zeros(r.shape[:2], np.uint8); cv2.fillPoly(m, [((P-(x0, y0))*16).astype(np.int32)], 255, cv2.LINE_AA, 4); a = (m.astype(np.float32)/255*fill)[..., None]; r[:] = (r*(1-a)+np.array(C8(col), np.float32)*a).astype(np.uint8)
        if w > 0: cv2.polylines(s.im, [q], closed, C8(col), max(1, int(round(w))), cv2.LINE_AA, 4)
    def dash(s, P, col, w, on=26.0, off=17.0, L=1e9):
        """虚线，画到长度 L 为止"""
        P = np.asarray(P, float); t = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]; u = 0.0; E_ = min(L, t[-1])
        while u < E_: v = np.linspace(u, min(u+on, E_), 6); s.poly(np.stack([np.interp(v, t, P[:, k]) for k in (0, 1)], 1), col, w, closed=False); u += on+off
    def text(s, c, t, h, col, a=1.0):
        """看图的人正着读：在底图里转九十度"""
        from PIL import Image, ImageDraw, ImageFont; f = ImageFont.truetype(FONT, int(h)); w = int(f.getlength(t))+8; m = Image.new("L", (w, int(h*1.4)), 0); ImageDraw.Draw(m).text((w/2, h*0.7), t, font=f, fill=255, anchor="mm"); m = np.rot90(np.asarray(m, np.float32)/255*a); hh, ww = m.shape; x0 = max(0, int(c[0]-ww/2)); y0 = max(0, int(c[1]-hh/2)); r = s.im[y0:y0+hh, x0:x0+ww]; m = m[:r.shape[0], :r.shape[1]]; r[:] = (r*(1-m[..., None])+np.array(C8(col), np.float32)*m[..., None]).astype(np.uint8)
def symbol(L, p, side, kind, k=1.0, num=None, a=1.0, sz=1.0, dead=False):
    """我方长方框、对方菱形；里面椭圆是坦克，加叉是步战车，圆顶弧是防空，斜杠是侦察，黑点是炮兵。打掉的变灰打叉"""
    if k <= 0: return
    c = px(p); col = (0.30, 0.32, 0.34) if dead else BLUE if side == "blue" else RED; q = 1.25*sz*S_*(1+0.8*(1-min(k, 1.0))); w = 3.2*sz; th = np.linspace(0, 2*math.pi, 33)[:-1]; wh = (0.72, 0.72, 0.70) if dead else (0.97, 0.97, 0.95)
    if side == "blue": hx, hy = 27*q, 18*q; P = np.array([[-hx, -hy], [hx, -hy], [hx, hy], [-hx, hy]])
    else: r = 26*q; hx, hy = 14*q, 10*q; P = np.array([[0, -r], [r, 0], [0, r], [-r, 0]])
    L.poly(c+RT(P), INK, w+3.6); L.poly(c+RT(P), col, w, fill=0.80*min(k, 1.0)); ex, ey = (15*q, 8.5*q) if side == "blue" else (12.0*q, 6.4*q)
    if kind in ("99a", "t90m", "t72b3", "zbd04g", "bmp2", "bmpt"): L.poly(c+RT(np.stack([ex*np.cos(th), ey*np.sin(th)], 1)), wh, 2.6*sz)
    if kind in ("zbd04g", "bmp2"): [L.poly(c+RT([[-hx*0.94, s*hy*0.94], [hx*0.94, -s*hy*0.94]]), wh, 1.8*sz, closed=False) for s in (-1, 1)]
    if kind in ("hq17", "pantsir"): t = np.linspace(math.pi, 2*math.pi, 20); L.poly(c+RT(np.array([0, hy*0.95])+np.stack([hx*0.86*np.cos(t), hy*1.45*np.sin(t)], 1)), wh, 2.6*sz, closed=False)
    if kind == "brdm2": L.poly(c+RT([[-hx, hy], [hx, -hy]]), wh, 2.4*sz, closed=False)
    if kind == "arty": L.poly(c+RT(np.stack([5.4*q*np.cos(th), 5.4*q*np.sin(th)], 1)), wh, 1.0, fill=1.0)
    if dead: [L.poly(c+RT([[-30*q, s*26*q], [30*q, -s*26*q]]), (0.06, 0.06, 0.06), 6.5*sz, closed=False) for s in (-1, 1)]
    if num and k > 0.8: e = c+RT([[-66*q, 0]])[0]; L.text(e+1.6, num, 40*sz*S_, INK, 0.8*a); L.text(e, num, 40*sz*S_, (0.90, 0.95, 1.0), a)
def drone(L, T):
    c = px(UN["DRONE"].p(T)); v = UN["DRONE"].p(T+0.5)-UN["DRONE"].p(T-0.5); h = math.atan2(v[1], v[0]); R = np.array([[math.cos(h), math.sin(h)], [-math.sin(h), math.cos(h)]]); P = c+(np.array([[17, 0], [3, 6], [-3, 40], [-9, 40], [-6, 5], [-20, 3], [-26, 13], [-31, 13], [-27, 0], [-31, -13], [-26, -13], [-20, -3], [-6, -5], [-9, -40], [-3, -40], [3, -6]])*S_*1.35)@R.T; L.poly(P, INK, 6.5); L.poly(P, (0.62, 0.82, 1.0), 1.5, fill=1.0)
def cone(L, a, b, w, col, al):
    """侦察机看着的那一块"""
    a, b = px(a), px(b); d = (b-a)/np.linalg.norm(b-a); n = np.array([-d[1], d[0]]); P = np.array([a, b+n*w*S_, b-n*w*S_]); L.poly(P, col, 0, fill=al); L.poly([a, b+n*w*S_], col, 1.4, closed=False); L.poly([a, b-n*w*S_], col, 1.4, closed=False)
def road(L):
    P = np.array([px(p) for p in B.ROAD.p[::20]]); L.poly(P, (0.10, 0.085, 0.065), 9.0, closed=False); L.poly(P, (0.80, 0.70, 0.50), 5.0, closed=False)
def clock(T): s = int(15*3600+12*60+T); return f"{s//3600:02d}:{s//60 % 60:02d}:{s % 60:02d}"
OURS = ["101", "102", "103", "104", "111", "112", "113", "114"]; GUNS = [(-260, -1010), (-150, -1040), (-40, -1010)]
def m1(L, t, T):
    """侦察机看见的纵队一个个标出来；我方八辆在沙脊背面，防空车、炮兵、后面那个连都在图上"""
    road(L); D = UN["DRONE"].p(T); cone(L, D, (-470, 2330, 0), 430, (0.55, 0.78, 1.0), 0.10*sm(t, 0.1, 0.6)); drone(L, T)
    P = B.UN["R1"].legs[0][1]; q0 = P.near(188, 2012); kz = np.array([px(P.at(u)[0]) for u in np.linspace(q0-330, q0+30, 40)]); k = sm(t, 1.9, 2.6)      # 预定射击地段
    if k > 0:
        for f in OURS[:4]: L.dash([px(UN[f].pos(T))+RT([[40, 0]])[0], kz[int(8+8*OURS.index(f))]], (0.10, 0.30, 0.70), 3.0, 26, 20, 2100*S_*k)
    for i, u in enumerate(shots2.COL): symbol(L, UN[u].pos(T), "red", UN[u].kind, (t-0.25-0.085*i)/0.16, sz=0.92)
    for i, u in enumerate(shots2.OV): symbol(L, UN[u].pos(T), "red", "t90m", (t-0.45-0.12*i)/0.16, sz=0.92)
    for u in OURS: symbol(L, UN[u].pos(T), "blue", "99a", num=u)
    for u in ("H1", "H2"): symbol(L, UN[u].pos(T), "blue", "hq17")
    for g in GUNS: symbol(L, g, "blue", "arty")
    for u in shots2.CO+shots2.IF: symbol(L, UN[u].pos(T), "blue", UN[u].kind)
def m2(L, t, T):
    """河谷里冒出来六辆；103、104 往西挪到能封住出口的地方"""
    road(L); D = UN["DRONE"].p(T); q = UN["F10"].pos(T); cone(L, D, q, 230, (0.55, 0.78, 1.0), 0.12); drone(L, T)
    for u in shots2.COL+shots2.OV:
        d = UN[u].dead; symbol(L, UN[u].pos(T), "red", UN[u].kind, 1.0, sz=0.92, dead=bool(d and d[0] < T))
    for i, u in enumerate(shots2.FL): symbol(L, UN[u].pos(T), "red", UN[u].kind, (t-0.25-0.13*i)/0.16, sz=0.74)
    ex = px(B.EXIT)
    for u, f in (("104", "F1"), ("103", "F2")):
        P = UN[u].legs[-1][1]; pts = np.array([px(P.at(a)[0]) for a in np.linspace(0, P.L, 60)]); n = np.linalg.norm(np.diff(pts, axis=0), axis=1).sum(); k = sm(t, 1.25, 2.35) if f == "F1" else 0.0; L.dash(pts, INK, 9.0, 30, 18, n*k); L.dash(pts, (0.35, 0.64, 1.0), 5.5, 30, 18, n*k); e = px(B.fpos(f)); j = sm(t, 2.4, 2.9)
        if j > 0: L.dash([e, ex], (0.10, 0.30, 0.70), 3.0, 26, 20, 1100*S_*j)
    if t > 2.45: r = 60*S_*(1+0.5*(1-sm(t, 2.45, 2.8))); th = np.linspace(0, 2*math.pi, 60); L.poly(ex+np.stack([r*np.cos(th), r*np.sin(th)], 1), (0.35, 0.64, 1.0), 5.0)
    for u in OURS:
        d = UN[u].dead; symbol(L, UN[u].pos(T), "blue", "99a", num=u, dead=bool(d and d[0] < T))
    symbol(L, UN["H2"].pos(T), "blue", "hq17"); symbol(L, UN["H1"].pos(T), "blue", "hq17"); [symbol(L, g, "blue", "arty") for g in GUNS]; [symbol(L, UN[u].pos(T), "blue", UN[u].kind) for u in shots2.CO+shots2.IF]
# 机位：看着图上哪一点（米）、离多远、俯角、方位、焦点从哪移到哪（都是图上的点）
VIEW = {"m1": dict(a=(-400, 2330), b=(60, 560), d=(3250, 4150), el=(46, 43), az=(86, 91), f0=(-430, 2350), f1=(60, 0), ft=(1.7, 2.6), mv=(1.15, 3.0)), "m2": dict(a=(-690, 1080), b=(-720, 900), d=(3750, 3350), el=(46, 43), az=(94, 90), f0=(-1100, 2050), f1=(-420, 0), ft=(1.0, 1.9), mv=(0.0, 3.7))}
_noise = {}
def pyr(im, n=3):
    o = [im]
    for _ in range(n): o.append(cv2.pyrDown(o[-1]))
    return o
def frame(name, i, n, w, h, T0):
    """斜着看那块屏：图是平面，按透视取样；近处远处虚焦；玻璃上的反光、灰、像素格"""
    t = i/FPS; T = T0+t; V = VIEW[name]; im = base().copy(); L = Lay(im); {"m1": m1, "m2": m2}[name](L, t, T); k = t/(n/FPS); k = 0.12*k+0.88*sm(t, *V["mv"]); mix = lambda p: p[0]+(p[1]-p[0])*k; c = np.array(V["a"])*(1-k)+np.array(V["b"])*k; hx, hy, hz = [B.wob(t, 60+j, 0.45) for j in range(3)]; el = math.radians(mix(V["el"])+0.12*hy); az = math.radians(mix(V["az"])+0.10*hx+90); d = mix(V["d"]); f = np.array([math.cos(az)*math.cos(el), math.sin(az)*math.cos(el), -math.sin(el)]); ro = np.array([*c, 0.0])-f*d+np.array([6*hx, 6*hz, 0]); r = np.cross(f, [0, 0, 1.0]); r /= np.linalg.norm(r); u = np.cross(r, f); tx = 0.40; ty = tx*h/w
    X, Y = np.meshgrid(((np.arange(w)+0.5)/w*2-1)*tx, (1-(np.arange(h)+0.5)/h*2)*ty); D = f[None, None]+X[..., None]*r+Y[..., None]*u; s = -ro[2]/np.minimum(D[..., 2], -1e-3); gx = ro[0]+D[..., 0]*s; gy = ro[1]+D[..., 1]*s; dist = s; mx = ((gx-X0)*S_).astype(np.float32); my = ((Y1-gy)*S_).astype(np.float32); sc = s*2*tx/w*S_/np.clip(-D[..., 2], 0.05, 1); lv = np.log2(np.maximum(sc*0.8, 1.0)).astype(np.float32); Pm = pyr(im); y = np.zeros((h, w, 3), np.float32)
    for j, q in enumerate(Pm): a = np.clip(1-np.abs(np.clip(lv, 0, len(Pm)-1)-j), 0, 1); y += cv2.remap(q, (mx+0.5)/2**j-0.5, (my+0.5)/2**j-0.5, cv2.INTER_LINEAR, borderMode=cv2.BORDER_CONSTANT, borderValue=(4, 4, 4)).astype(np.float32)*(a/255)[..., None]
    y = 0.020+y*0.98; g = 1+0.022*np.cos(mx*2*math.pi/3.4)*np.clip(1.6-sc, 0, 1); y = y*g[..., None]; y = y**2.2*1.15      # 到这里是线性光
    foc = lambda p: float((np.array([*p, 0.0])-ro)@f); fd = foc(V["f0"]); fe = foc(V["f1"]); fd = fd+(fe-fd)*sm(t, *V["ft"]); z = dist; coc = np.abs(z-fd)/z*22.0*w/1920; o = y; bl = [y]+[cv2.GaussianBlur(y, (0, 0), q*w/1920) for q in (1.4, 3.2, 6.5)]; lvl = np.interp(coc, [0, 2.2, 5.5, 12], [0, 1, 2, 3]).astype(np.float32); y = sum(bl[j]*np.clip(1-np.abs(lvl-j), 0, 1)[..., None] for j in range(4))
    Xn, Yn = X/tx, Y/ty; rs = np.random.RandomState(4); du = _noise.get((w, h))
    if du is None:
        du = np.zeros((h, w), np.float32)
        for _ in range(900): q = rs.rand(2)*(w, h); cv2.circle(du, (int(q[0]*8), int(q[1]*8)), int((0.5+2.2*rs.rand()**4)*8*w/1920), float(0.15+0.85*rs.rand()), -1, cv2.LINE_AA, 3)
        for _ in range(26): a = rs.rand(2)*(w, h); b = a+rs.randn(2)*(160, 60)*w/1920; cv2.line(du, tuple(int(v) for v in a), tuple(int(v) for v in b), float(0.10+0.25*rs.rand()), 1, cv2.LINE_AA)
        sm_ = cv2.GaussianBlur(rs.rand(h//8, w//8).astype(np.float32), (0, 0), 9); sm_ = cv2.resize((sm_-sm_.min())/(sm_.max()-sm_.min()), (w, h), interpolation=cv2.INTER_CUBIC); du = cv2.GaussianBlur(du, (0, 0), 1.3*w/1920)*0.6+0.22*np.clip(sm_-0.45, 0, 1); _noise[(w, h)] = du
    gl = np.exp(-(((Xn-0.55-0.04*hx-0.05*k)*1.0+(Yn-0.8)*0.35)**2/0.16+((Yn-0.9)**2)/0.55)); y = y+gl[..., None]*np.array([0.085, 0.090, 0.100], np.float32)*0.42+(du*(0.018+0.16*gl))[..., None]*np.array([1.0, 0.97, 0.92], np.float32)      # 舱盖漏进来的天光
    hud = np.zeros((h, w), np.float32); K = w/1920; y = y*(1-0.42*ss(np.sqrt((Xn*0.95)**2+(Yn*0.70)**2), 0.55, 1.35))[..., None]; B_ = cv2.GaussianBlur(cv2.resize(y, (w//4, h//4), interpolation=cv2.INTER_AREA), (0, 0), 9*K); y = y+cv2.resize(B_, (w, h), interpolation=cv2.INTER_LINEAR)*0.10; y = np.clip(y, 0, 1)**(1/2.2); l = y.mean(-1, keepdims=True); r_ = np.random.RandomState(i+7); gn = cv2.GaussianBlur(r_.randn(h, w).astype(np.float32), (0, 0), 0.55)[..., None]*1.6; y = y+gn*0.0085*(0.35+1.1*np.sqrt(np.clip(l*(1-l)*4, 0, 1))); return np.clip(y, 0, 1)
def main(a):
    S = shots2.SH[a.shot]; w = a.w; h = int(round(804*w/1920/2))*2; out = a.out or f"{F}/c2/{a.shot}"; os.makedirs(out, exist_ok=True)
    for i in (eval(a.frames) if a.frames else range(S.n)):
        o = f"{out}/{i:04d}."+("jpg" if a.jpg else "png"); t0 = time.time()
        if not a.jpg and os.path.exists(o): continue
        y = frame(S.map, i, S.n, w, h, S.T0); cv2.imwrite(o+".tmp."+o[-3:], (y[..., ::-1]*255+0.5).astype(np.uint8)); os.replace(o+".tmp."+o[-3:], o); print("COMP", a.shot, i, round(time.time()-t0, 1), "s", flush=True)
def sheet(out):
    """film2/态势图.jpg：正北朝上的一张总图，双方位置、路线、编号的几件事"""
    global RT; keep = RT; RT = lambda Q: np.asarray(Q, float); from PIL import Image, ImageDraw, ImageFont; im = base().copy(); L = Lay(im); road(L); C = lambda p: px(p)
    def path(pts, col, w=6.0, dash=False): (L.dash if dash else lambda P, c, w: L.poly(P, c, w, closed=False))(np.array([C(p) for p in pts]), col, w)
    seg = lambda u, a, b, st=2.0: [UN[u].pos(T)[:2] for T in np.arange(a, b+0.01, st)]
    path(seg("F9", 40, 324), RED, 7, True); path(seg("104", 148, 216), BLUE, 6, True); path(seg("C4", 300, 460), BLUE, 6, True); path(seg("K2", -340, -262), RED, 5, True); path([UN["KA1"].p(T)[:2] for T in range(60, 95)], RED, 5, True); path([UN["DRONE"].p(T)[:2] for T in range(66, 180, 2)], (0.35, 0.62, 0.95), 5, True)
    for a, b, c in (("101", "R1", BLUE), ("112", "R7", BLUE), ("103", "P2", BLUE), ("O7", "102", RED), ("KA1", "114", RED)): p = UN[a].pos(0)[:2] if a != "KA1" else UN[a].p(97)[:2]; q = UN[b].pos(12 if b != "102" else 54)[:2]; L.dash([C(p), C(q)], c, 2.5, 20, 16)
    for u in shots2.COL+shots2.OV+["P1"]: symbol(L, UN[u].pos(0 if u != "P1" else 100), "red", UN[u].kind)
    for i, u in enumerate(shots2.FL): symbol(L, UN[u].pos(150), "red", UN[u].kind)
    symbol(L, UN["K2"].pos(-300), "red", "brdm2"); [symbol(L, UN[k].p(97), "red", "heli") for k in ("KA1", "KA2")]
    for u in OURS: symbol(L, UN[u].pos(0), "blue", "99a")
    for u in ("H1", "H2"): symbol(L, UN[u].pos(0), "blue", "hq17")
    for g in GUNS: symbol(L, g, "blue", "arty")
    for u in shots2.CO+shots2.IF: symbol(L, UN[u].pos(330), "blue", UN[u].kind)
    for i in range(1, 5): symbol(L, UN[f"Z{i}"].p(350), "blue", "heli")
    drone(L, 145); RT = keep; I = Image.fromarray(im[int((Y1-3500)*S_):int((Y1+1250)*S_)]); d = ImageDraw.Draw(I); f = ImageFont.truetype("/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc", 66); oy = (Y1-3500)*S_
    for x, y, t, c in ((-560, 3170, "山口", INK), (420, 2130, "第一梯队 17 辆", RED), (-60, 2840, "台地掩护 3 辆", RED), (-1960, 1500, "第二梯队 6 辆走河谷", RED), (-2190, 1990, "卡-52", RED), (-560, 2790, "", RED), (560, 660, "侦察车 3 辆", RED), (560, 90, "两个排 8 辆 99A", BLUE), (250, -430, "红旗-17", BLUE), (-640, -930, "炮兵", BLUE), (640, -800, "坦克连 12 辆", BLUE), (-1010, -150, "103、104 去堵出口", BLUE), (700, -150, "直-10", BLUE), (-900, 860, "侦察机", BLUE)):
        X, Y = C((x, y)); d.text((X, Y-oy), t, font=f, fill=tuple(int(v*215) for v in c), anchor="lm", stroke_width=5, stroke_fill=(236, 232, 222))
    I = I.resize((I.width*1500//I.width, I.height*1500//I.width), Image.LANCZOS); I.save(out, quality=88); print(out, I.size)
if __name__ == "__main__":
    import sys; sheet(sys.argv[1])
