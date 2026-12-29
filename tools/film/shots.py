"""微电影分镜场景（12 个镜头，剧情版约 62 秒）。
预览：FILM=.. python shots.py s05a --step 12 --w 480 --spp 2 --out <目录>
正片：FILM=.. python shots.py s05a --w 1920 --spp 12"""
import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lib import *
DAWN = "industrial_sunset_02_puresky_8k"; RISE = "rocky_ridge_puresky_8k"; DAY = "table_mountain_1_puresky_8k"; DUSK = "belfast_sunset_puresky_8k"
def shake(t, amp, seed=0, f=2.2): return np.array([wob(t, seed+1, f), wob(t, seed+2, f), wob(t, seed+3, f)])*amp
def burst(t, t0, amp, tau=0.35, f=11, seed=0):
    """爆炸 / 开炮带来的镜头震动"""
    if t < t0: return np.zeros(3)
    k = amp*math.exp(-(t-t0)/tau); return np.array([wob(t, seed+5, f), wob(t, seed+6, f), wob(t, seed+7, f)])*k
def flash(t, t0, w, dur=0.12): return w*math.exp(-((t-t0)/dur)**2*2.5) if t >= t0-0.02 else 0.0
def battle(cell=3.2): return HF(cell=cell, amp=0.9*cell/3.2, rot=math.pi/2, off=(500*cell/3.2, -30*cell/3.2))
SUNB = 165.0                                       # 战斗段太阳方位（朝北看时在左前方）
def day(e=5.2, el=17, ex=1.0): return sky(DAY, SUNB, strength=1.0*ex, sun=(1.0, 0.86, 0.68), sun_e=e*ex, sun_el=el, sun_ang=0.6)
def rocks(hf, c, r0, r1, n, seed=0, az=None, spread=math.pi, smin=1.0, smax=1.0, avoid=(), clear=3.0, bush=0.18):
    """在镜头附近撒石头 / 灌木（单块，半埋）；避开坦克路径"""
    R = np.random.RandomState(seed); st = [o for o in props("namaqualand_stones_01") if o.name.endswith("LOD1")]; bo = [o for o in props("namaqualand_boulder_02") if o.name.endswith("LOD2")]; bu = [o for o in props("wild_rooibos_bush") if o.name.endswith("LOD1")]; n = int(n*3); k = 0
    while k < n:
        a = R.uniform(-spread, spread)+(az or 0); r = r0+(r1-r0)*R.rand()**0.8; x, y = c[0]+r*math.cos(a), c[1]+r*math.sin(a)
        if any(np.isfinite(p.project(np.array([x]), np.array([y]), clear)[2][0]) for p in avoid): k += 0.2; continue
        k += 1; u = R.rand()
        if u < bush: scatter(bu, [(x, y)], hf, 0.8*smin, 1.7*smax, int(k*7)+seed, 0.02)
        elif u < bush+0.07 and r > r0*2.2: scatter(bo, [(x, y)], hf, 0.14*smin, 0.34*smax, int(k*7)+seed, 0.22)
        else: q = R.lognormal(0, 0.55); scatter(st, [(x, y)], hf, 0.9*smin*q, 2.2*smax*q, int(k*7)+seed, 0.012)

# ---------------- 1 拂晓，沙脊上三辆 99A 的剪影 ----------------
def s01():
    """超长焦：太阳从沙脊后面冒出来，三辆车的剪影压在上面。镜头缓缓升高，太阳跟着露出来"""
    new(); hf = battle(2.2); X = [-19.5, -3.0, 12.5]; cy = [crest(hf, x, 40, 100) for x in np.linspace(-40, 40, 9)]; line = Path([(x, y-0.6) for x, y in zip(np.linspace(-40, 40, 9), cy)]); hf.road(line.p, half=2.4, blend=6, sm=9)
    zt = float(np.mean([hf(*line.at(40+x)[0]) for x in X])); yt = float(np.mean([line.at(40+x)[0][1] for x in X])); D = 250.0; c0 = np.array([-2.0, yt-D]); z0 = zt-D*math.tan(rad(2.02)); hf.clear(-2, c0[1], z0, yt, zt)
    d = sky(DAWN, 88.9, strength=1.0, sun=(1, 0.55, 0.28), sun_e=1.6, sun_el=2.3, sun_ang=0.6); mat = sand("sand", TEX); terrain(hf, c0, rad(90), rad(17), mat, near=9, far=9000, nr=1100, na=1300, back=False)
    def cam(t): k = float(smooth(t, -0.6, 5.6)); return look(np.array([c0[0]+2.4*k, c0[1], z0+3.0*k])+shake(t, 0.004, 1, 0.5), (-3.4+0.5*k, yt, zt+1.75))
    s = Shot("s01", 5.0, cam, lens=165, fstop=5.6, focus=lambda t: D-2)
    for i, (x, n) in enumerate(zip(X, ("103", "101", "102"))): s.add(Tank99(n, line, drive_const(0, line.L/2+x), hf, turret=lambda t, i=i: rad([-14, 4+5*float(smooth(t, 0.8, 4.2)), 10][i]), gun=lambda t, i=i: rad([3, 4.5, 2][i]), seed=i))
    return s, d

# ---------------- 2 特写：履带 / 炮口 / 发动机 ----------------
def close_set(az, el=7, sm=1.0, seed=2):
    new(); hf = HF(off=(60, 140), rot=0.0, rough=1.0); path = Path([(75, -60), (74, -20), (72, 20), (68, 80)]); hf.road(path.p, half=5, blend=18, sm=16); d = sky(RISE, az, strength=0.9, sun=(1, 0.66, 0.38), sun_e=4.6, sun_el=el, sun_ang=0.6); return hf, path, d
def s02a():
    hf, path, d = close_set(48, 8); u0 = 60.0; (x, y), a = path.at(u0); f = np.array([math.cos(a), math.sin(a)]); r = np.array([f[1], -f[0]]); v = lambda t: float(key(t, [(0, 0), (0.25, 0), (0.7, 1.5), (1.6, 2.6)])); drv = drive_key([(-1, 0), (0.22, 0), (0.65, 0.75), (1.6, 1.5), (3, 2)]); drive = lambda t: u0+drv(t)
    c = np.array([x, y])+r*2.75+f*5.9; z = float(hf(*c))+0.36; mat = sand("sand", TEX, trail=1); terrain(hf, c, a+math.pi*0.72, rad(110), mat, near=0.25, nr=900, na=1500, paths=[path], rip_geo=0.9); rocks(hf, c, 1.4, 16, 26, 3, az=a+math.pi*0.75, spread=1.1, avoid=[path], clear=2.6, smin=0.8, smax=0.9)
    def cam(t): p = np.array([*(c+f*0.42*float(smooth(t, 0.3, 1.8))), z+0.03*t])+shake(t, 0.004, 3, 1.2)+burst(t, 0.3, 0.004, 0.8, 9); q = np.array([x, y])+r*1.50+f*(3.0+0.35*t); return look(p, (*q, z+0.26))
    s = Shot("s02a", 1.5, cam, lens=33, fstop=2.4, focus=lambda t: 2.75-0.6*float(drv(t))); s.add(Tank99("101", path, drive, hf, seed=1)); return s, d
def s02b():
    hf, path, d = close_set(20, 9); u0 = 60.0; (x, y), a = path.at(u0); f = np.array([math.cos(a), math.sin(a)]); r = np.array([f[1], -f[0]]); z = float(hf(x, y)); T = Tank99("101", path, lambda t: u0, hf, turret=lambda t: rad(3.5-12.5*float(smooth(t, 0.05, 1.4))), gun=lambda t: rad(0.2+2.6*float(smooth(t, 0.2, 1.4))), seed=1); mz = np.array(T.muzzle(0.75)); c = mz[:2]+f*1.5+r*1.05
    mat = sand("sand", TEX, trail=0); terrain(hf, c, a+math.pi*0.86, rad(100), mat, near=0.6, nr=600, na=1100)
    def cam(t): return look(np.array([*(c+r*0.12*t), mz[2]+0.10])+shake(t, 0.003, 3, 0.9), (*(mz[:2]-f*1.7-r*0.10), mz[2]-0.05))
    s = Shot("s02b", 1.5, cam, lens=50, fstop=2.0, focus=lambda t: float((Vector(cam(t).translation)-T.muzzle(t)).length)+0.05); s.add(T); s.meta["muzzle"] = lambda t: T.muzzle(t); return s, d
def s02c():
    hf, path, d = close_set(140, 9); u0 = 58.0; (x, y), a = path.at(u0); f = np.array([math.cos(a), math.sin(a)]); r = np.array([f[1], -f[0]]); drv = drive_key([(-1, 0), (0.35, 0), (0.8, 1.6), (1.6, 3.4), (3, 4)]); z = float(hf(x, y)); c = np.array([x, y])-f*7.6-r*2.7; mat = sand("sand", TEX, trail=1); terrain(hf, c, a+0.25, rad(100), mat, near=0.5, nr=800, na=1300, paths=[path], rip_geo=0.5); rocks(hf, c, 2.2, 22, 22, 5, az=a, spread=0.9, avoid=[path], clear=2.8)
    def cam(t): return look(np.array([*(c+f*0.25*t), z+1.25])+shake(t, 0.006, 3, 1.4), (*(np.array([x, y])-f*0.6+f*0.5*drv(t)), z+1.45))
    s = Shot("s02c", 1.5, cam, lens=32, fstop=2.8, focus=lambda t: 5.6+0.6*drv(t)); T = s.add(Tank99("102", path, lambda t: u0+drv(t), hf, turret=lambda t: rad(3), seed=4)); s.meta["hull"] = lambda t: T.hull(t)[0]; return s, d

# ---------------- 3 日出，纵队穿过沙海（航拍） ----------------
def s03():
    new(); hf = HF(cell=3.2, amp=0.62, rot=math.pi/2, off=(500, 150)); path = Path([(-330, 214), (-240, 206), (-160, 214), (-80, 226), (0, 208), (90, 214), (180, 226), (260, 206), (340, 200)]); hf.road(path.p, half=6, blend=30, sm=20); d = sky(RISE, 22, strength=0.85, sun=(1, 0.60, 0.32), sun_e=5.4, sun_el=10.5, sun_ang=0.6); V = 9.0; U0 = 150.0
    uc = lambda t: U0-26*2-13+(V+6.3)*t-0.25*t*t
    def c(t): (x, y), a = path.at(uc(t)); w = -9.5-0.9*t; return np.array([x-math.sin(a)*w, y+math.cos(a)*w, float(hf(*path.at(uc(t))[0]))+4.6+1.35*t+0.13*t*t])
    mat = sand("sand", TEX, trail=3); terrain(hf, c(2.0)[:2], rad(6), rad(150), mat, near=1.6, far=9000, nr=1200, na=1900, paths=[path]*3)
    def cam(t): (tx, ty), _ = path.at(U0+V*t+6-3*t); return look(c(t)+shake(t, 0.05, 4, 0.4), (tx, ty+2.0, float(hf(tx, ty))+3.4+0.75*t))
    s = Shot("s03", 5.0, cam, lens=25)
    for i, n in enumerate(("101", "102", "103")): s.add(Tank99(n, path, lambda t, i=i: U0+V*t-26.0*i+(0.6*math.sin(t*0.7+i*2)), hf, turret=lambda t, i=i: rad([0, 24, -26][i]+3*math.sin(t*0.6+i)), gun=lambda t: rad(1.5), seed=i*3))
    s.meta["hulls"] = lambda t: [np.array(r.hull(t)[0]).tolist() for r in s.rigs]; return s, d

# ---------------- 4 炮长镜 ----------------
def s04():
    """炮长镜：低倍从左往右搜索 → 沙脊上一点反光 → 切高倍：一辆 T-90M 正从脊后爬上来，炮口转向这边"""
    new(); hf = battle(); d = day(); cy = [crest(hf, x, 60, 140) for x in (-20, -10, 0, 10, 20)]; e = Path([(12, cy[3]+34), (11, cy[3]+12), (10, cy[3]+4), (8, cy[3]-18)]); hf.road(e.p, half=2.4, blend=11, sm=5, sink=-0.2); c = np.array([-30.0, -330.0]); zc = float(hf(*c))+22; mat = sand("sand", TEX); (tx, ty), _ = e.at(27.0); p0 = np.array([tx, ty]); q = c+(p0-c)*np.linspace(0.5, 0.995, 1200)[:, None]; r = np.linalg.norm(q-c, axis=1); los = lambda u: zc+float(((hf(q[:, 0], q[:, 1])-zc)/r).max())*np.linalg.norm(np.array(e.at(u)[0])-c); U_ = np.linspace(4, 36, 65); PZ = np.array([los(u) for u in U_])+np.interp(U_, [4, 10, 16.5, 21.5, 26, 30.5, 36], [-4.8, -3.6, -2.45, -1.80, -1.20, -1.10, -1.10])
    def pad(x, y, h):       # 脊后修一块缓坡阵地：车身基本放平，只露炮塔
        x, y, h = np.broadcast_arrays(np.asarray(x, float), np.asarray(y, float), np.asarray(h, float)); u, v, _ = e.project(x.ravel(), y.ravel(), 12.0); u = u.reshape(h.shape); v = v.reshape(h.shape); ok = np.abs(v) < 11.9; w = np.where(ok, (1-smooth(np.abs(v), 3.4, 10.0))*smooth(u, 6, 12)*(1-smooth(u, 30.6, 33.2)), 0.0); return h+w*(np.interp(np.clip(np.nan_to_num(u), 4, 36), U_, PZ)-h)
    hf.mods.append(pad); T = np.array([tx, ty, float(hf(tx, ty))+1.85]); L = float(np.linalg.norm(T-np.array([*c, zc]))); az = math.atan2(ty-c[1], tx-c[0]); el0 = math.atan2(T[2]-zc, np.linalg.norm(T[:2]-c)); terrain(hf, c, az+rad(0.7), rad(9.5), mat, near=60, nr=1700, na=1500, back=False)
    lens = lambda t: 430*(1250/430)**float(smooth(t, 2.34, 2.47))
    def ang(t): return key(t, [(0, -1.75), (0.8, -1.12), (1.5, -0.50), (2.05, 0.12), (2.34, 0.16), (2.55, 0.13), (2.95, 0.0), (4, 0)]), key(t, [(0, -0.40), (1.0, -0.30), (2.1, 0.03), (2.34, 0.05), (2.55, 0.05), (2.95, 0), (4, 0)])
    def cam(t):
        a, b = ang(t); j = burst(t, 2.95, 0.10, 0.22, 7); f = 1-float(smooth(t, 2.95, 3.4)); k = 430/lens(t); k = 0.35+0.65*k; a = a+0.018*wob(t, 2, 1.7)*(0.35+f)*k+j[0]; b = b+0.022*wob(t, 4, 2.1)*(0.35+f)*k+j[1]-0.10*math.exp(-((t-3.1)/0.12)**2); A = az-rad(a); el = el0+rad(b); p = np.array([*c, zc]); return look(p, p+L*np.array([math.cos(A)*math.cos(el), math.sin(A)*math.cos(el), math.sin(el)]), rad(0.4*wob(t, 7, 0.9)*f*k))
    TU = lambda t: rad(key(t, [(0, -36), (2.4, -30), (3.45, 1.0), (5, 2.0)]))
    s = Shot("s04", 4.0, cam, lens=lens); E_ = s.add(t90(e, lambda t: key(t, [(-1, 16.0), (0, 16.5), (1.5, 18.4), (2.3, 21.6), (3.3, 26.0), (4, 27.0), (5, 27.4)]), hf, turret=TU, gun=lambda t: rad(-0.8+2.4*(1-float(smooth(t, 2.7, 3.5))))-math.asin(float(E_.hullM(t)[2][1]))*math.cos(TU(t))))
    s.meta["glint"] = lambda t: np.array(E_.fn(t)["turret"] @ Vector((0.62, 0.55, 1.02))); s.meta["muz"] = lambda t: E_.muzzle(t); s.meta["tgt"] = lambda t: np.array(E_.fn(t)["turret"] @ Vector((0, 0, 0.55))); s.meta["ang"] = lambda t: list(ang(t)); s.meta["range"] = lambda t: [L]; s.light(lambda t: (np.array(E_.muzzle(t))+np.array([0, -1.6, 0.2]), flash(t, 3.80, 6e4, 0.08)), 0.7, (1, 0.62, 0.30)); return s, d

# ---------------- 5 伏击 ----------------
def convoy(hf): p1 = Path([(-14, -150), (-12, -100), (-9, -60), (-6, -20), (-4, 25)]); p2 = Path([(4, -150), (6, -100), (9, -60), (13, -20), (18, 25)]); [hf.road(p.p, half=4.5, blend=14, sm=16) for p in (p1, p2)]; return p1, p2
def s05a():
    new(); hf = battle(); d = day(); p1, p2 = convoy(hf); h2 = drive_key([(-1, 6), (0.55, 6), (0.75, 1.2), (1.0, 0), (9, 0)]); h1 = drive_key([(-1, 6.2), (0.7, 6.2), (1.25, 0.0), (9, 0)]); H = 0.55; T1 = Tank99("101", p1, lambda t: 62+h1(t), hf, turret=lambda t: rad(2-10*float(smooth(t, 0.8, 2.2))), gun=lambda t: rad(1), seed=1); T2 = Tank99("102", p2, lambda t: 86+h2(t), hf, turret=lambda t: rad(-6), gun=lambda t: rad(1), kick=lambda t: rad(3.0*math.exp(-(t-H)/0.22)*math.sin((t-H)*17)) if t > H else 0, seed=5)
    pos = lambda T, t: np.array(T.hull(t)[0].translation); hit = np.array(T2.hull(H)[0] @ Vector((-1.6, 3.9, 0.3))); c = pos(T1, 0.4)+np.array([5.6, -8.6, 0]); c[2] = float(hf(c[0], c[1]))+1.95; hf.crater(hit[0], hit[1], 1.7, 0.45); mat = sand("sand", TEX, trail=2); terrain(hf, c[:2], rad(75), rad(100), mat, near=0.6, nr=850, na=1400, paths=[p1, p2]); rocks(hf, c, 2.5, 26, 26, 7, az=rad(78), spread=0.75, avoid=[p1, p2], clear=2.6)
    def cam(t): p = c+np.array([0.15, 3.2*t-0.5*t*t, 0.04*t])+shake(t, 0.022, 2, 1.5)+burst(t, H+0.03, 0.11, 0.30, 9); k = float(smooth(t, 0.55, 1.3)); return look(p, pos(T1, t)*(0.58-0.34*k)+(hit+np.array([0, 0, 0.6]))*(0.42+0.34*k)+np.array([0, 0, 1.0-0.2*k])+burst(t, H+0.03, 0.30, 0.25, 8, 3))
    s = Shot("s05a", 2.25, cam, lens=24, fstop=5.6, focus=lambda t: 17.0); s.add(T1, T2); s.meta["hit"] = lambda t: hit; s.light(lambda t: (hit+np.array([-1.0, 0.6, 1.6]), flash(t, H, 7e4, 0.10)), 0.8, (1, 0.62, 0.30)); return s, d
def s05b():
    new(); hf = battle(); d = day(); p1, p2 = convoy(hf); drv = drive_key([(-1, 0), (0.15, 0), (0.7, -3.2), (2.4, -5.2), (4, -5.5)]); T1 = Tank99("101", p1, lambda t: 96+drv(t), hf, turret=lambda t: rad(-4), gun=lambda t: rad(1.5), seed=1); T2 = Tank99("102", p2, lambda t: 101.0, hf, turret=lambda t: rad(-6-8*float(smooth(t, 0.4, 2.2))), gun=lambda t: rad(1), seed=5); T2.break_track("L", -1.0); q = np.array(T1.hull(0)[0].translation); c = q+np.array([13.0, 68.0, 0]); c[2] = float(hf(c[0], c[1]))+1.7
    h2 = np.array(T2.hull(0)[0] @ Vector((-1.6, 3.9, 0.3))); hf.crater(h2[0], h2[1], 1.9, 0.5); mat = sand("sand", TEX, trail=2); terrain(hf, c[:2], rad(-101), rad(44), mat, near=1.5, nr=850, na=1400, paths=[p1, p2]); rocks(hf, c, 9.0, 64, 40, 9, az=rad(-101), spread=0.24, avoid=[p1, p2], clear=2.6)
    def cam(t): p = c+np.array([0.05*t, -0.25*t, 0])+shake(t, 0.02, 9, 1.8)+burst(t, 0.42, 0.05, 0.3, 10); return look(p, np.array(T1.hull(t)[0].translation)*0.75+q*0.25+np.array([0.8, 0, 2.0+0.9*float(smooth(t, 0.5, 1.6))]))
    s = Shot("s05b", 3.0, cam, lens=92, fstop=4.0, focus=lambda t: float(np.linalg.norm(np.array(T1.hull(t)[0].translation)-c))-3.0); s.add(T1, T2); s.meta["hull"] = lambda t: T1.hull(t)[0]; s.meta["turret"] = lambda t: T1.pose(t)["turret"]; s.meta["hull2"] = lambda t: T2.hull(t)[0]; s.light(lambda t: (q+np.array([0, 3.2, 2.6]), flash(t, 0.40, 5e3, 0.07)), 0.3, (1, 0.7, 0.4)); return s, d

# ---------------- 6 还击 ----------------
def fire_set(): new(); hf = battle(); p1, p2 = convoy(hf); return hf, p1, p2, day()
def s06a():
    hf, p1, p2, d = fire_set(); T1 = Tank99("101", p1, lambda t: 86.0, hf, turret=lambda t: rad(key(t, [(0, 52), (0.36, 45), (1.30, 14), (1.58, 10.4), (1.85, 11)])), gun=lambda t: rad(key(t, [(0, 2.5), (1.2, 0.2), (1.85, 0.6)])), seed=1); q = np.array(T1.hull(0)[0].translation); c = q+np.array([-2.6, 9.6, 0]); c[2] = float(hf(c[0], c[1]))+1.75; mat = sand("sand", TEX, trail=2); terrain(hf, c[:2], rad(-80), rad(100), mat, near=0.6, nr=700, na=1200, paths=[p1, p2]); G = lambda t: T1.pose(t)["turret"] @ Vector((0, 1.1, 0.35))
    s = Shot("s06a", 2.0, lambda t: look(c+np.array([0, -0.34*t, 0])+shake(t, 0.007, 5, 1.6), np.array(G(1.9))*0.8+np.array(G(t))*0.2+np.array([0.25, 0, 0.05])), lens=42, fstop=2.0, focus=lambda t: float((Vector(c)-T1.muzzle(t)).length)*0.35+float((Vector(c)-G(t)).length)*0.65); s.add(T1); return s, d
def s06b():
    hf, p1, p2, d = fire_set(); F0 = 0.92; rec = lambda t: 0.0 if t < F0 else 0.62*(math.exp(-((t-F0-0.045)/0.03)**2) if t < F0+0.045 else math.exp(-(t-F0-0.045)/0.16)); T1 = Tank99("101", p1, lambda t: 86.0-(0.16*(1-math.exp(-(t-F0)/0.07))*math.exp(-(t-F0)/0.5) if t > F0 else 0), hf, turret=lambda t: rad(11), gun=lambda t: rad(0.6), recoil=rec, kick=lambda t: 0 if t < F0 else rad(2.3*math.sin((t-F0)*11)*math.exp(-(t-F0)/0.24)), seed=1)
    m = np.array(T1.muzzle(0)); g = np.array(T1.pose(0)["gun"].to_3x3() @ Vector((0, 1, 0))); r = np.array([g[1], -g[0], 0]); c = m+r*8.2-g*1.9; c[2] = float(hf(c[0], c[1]))+0.85; mat = sand("sand", TEX, trail=2); terrain(hf, c[:2], math.atan2(-r[1], -r[0]), rad(112), mat, near=0.5, nr=900, na=1500, paths=[p1, p2], rip_geo=0.6); rocks(hf, c, 1.8, 24, 30, 11, az=math.atan2(-r[1], -r[0]), spread=0.9, avoid=[p1, p2], clear=2.6)
    def cam(t): return look(c+np.array([0, 0, 0.03*t])+shake(t, 0.006, 5, 1.3)+burst(t, F0+0.02, 0.13, 0.28, 10), m-g*1.3+np.array([0, 0, -0.35])+burst(t, F0+0.02, 0.30, 0.22, 9, 4))
    s = Shot("s06b", 2.25, cam, lens=23, fstop=5.6, focus=lambda t: 8.6); s.add(T1); s.meta["muzzle"] = lambda t: T1.muzzle(t); s.meta["gundir"] = lambda t: g; s.light(lambda t: (m+g*1.8, flash(t, F0+0.01, 5e4, 0.05)), 0.9, (1, 0.60, 0.28)); return s, d

def sabot(fn):
    """脱壳穿甲弹：钨芯 + 尾翼 + 三瓣弹托；fn(t)->(弹体矩阵, 分离程度 0..1)"""
    def mesh(nm, prof, a0, a1, n, mat):
        bm = bmesh.new(); A = np.linspace(a0, a1, n); V = [[bm.verts.new((r*math.cos(a), y, r*math.sin(a))) for y, r in prof] for a in A]
        for i in range(n-1):
            for j in range(len(prof)): k = (j+1) % len(prof); bm.faces.new((V[i][j], V[i+1][j], V[i+1][k], V[i][k]))
        if a1-a0 < 6.2: bm.faces.new(V[0]); bm.faces.new(V[-1][::-1])
        me = bpy.data.meshes.new(nm); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6); bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(me); bm.free(); me.materials.append(mat); [setattr(p, "use_smooth", True) for p in me.polygons]
        o = bpy.data.objects.new(nm, me); bpy.context.scene.collection.objects.link(o); md = o.modifiers.new("e", "EDGE_SPLIT"); md.split_angle = rad(35); return o
    import bmesh; al = bpy.data.materials.new("sab_al"); paint(al, base_rgb=(0.42, 0.34, 0.20), rough=0.36, metal=0.9, dust=0.25, wear=0.9, bevel=0, zlow=(-9, -8), spec=0.5); w = bpy.data.materials.new("sab_w"); paint(w, base_rgb=(0.16, 0.155, 0.15), rough=0.30, metal=0.95, dust=0.12, wear=0.4, bevel=0, zlow=(-9, -8), spec=0.5); O = {}
    O["rod"] = mesh("rod", [(-0.36, 0.0001), (-0.36, 0.014), (0.30, 0.014), (0.335, 0.012), (0.42, 0.0005)], 0, 2*math.pi, 40, w); bm = bmesh.new()
    for i in range(6):
        a = i*math.pi/3; c, s = math.cos(a), math.sin(a); q = [(0.012, -0.40), (0.050, -0.40), (0.050, -0.352), (0.012, -0.27)]
        for sg in (1, -1): bm.faces.new([bm.verts.new((r*c-sg*0.0012*s, y, r*s+sg*0.0012*c)) for r, y in (q if sg > 0 else q[::-1])])
        for j in range(4): (r0, y0), (r1, y1) = q[j], q[(j+1) % 4]; bm.faces.new([bm.verts.new(v) for v in ((r0*c-0.0012*s, y0, r0*s+0.0012*c), (r1*c-0.0012*s, y1, r1*s+0.0012*c), (r1*c+0.0012*s, y1, r1*s-0.0012*c), (r0*c+0.0012*s, y0, r0*s-0.0012*c))])
    me = bpy.data.meshes.new("fin"); bm.to_mesh(me); bm.free(); me.materials.append(w); O["fin"] = bpy.data.objects.new("fin", me); bpy.context.scene.collection.objects.link(O["fin"])
    prof = [(-0.17, 0.0145), (-0.17, 0.020), (-0.10, 0.026), (-0.045, 0.060), (-0.035, 0.0625), (-0.010, 0.0625), (0.0, 0.058), (0.02, 0.034), (0.07, 0.027), (0.115, 0.034), (0.135, 0.060), (0.15, 0.0615), (0.165, 0.0615), (0.17, 0.056), (0.155, 0.042), (0.13, 0.0145)]
    for i in range(3): O[f"p{i}"] = mesh(f"p{i}", prof, i*2*math.pi/3+0.02, (i+1)*2*math.pi/3-0.02, 22, al)
    class R: pass
    r = R(); r.o = O; r.deform = lambda a, b: None
    def pose(t):
        M, k = fn(t); q = {"rod": M @ Ry(rad(40)*t), "fin": M @ Ry(rad(40)*t)}
        for i in range(3):
            a = (i+0.5)*2*math.pi/3; e = Vector((math.cos(a), 0, math.sin(a))); ax = Vector((0, 1, 0)).cross(e); open_ = k*(1.0+0.12*i); q[f"p{i}"] = M @ Matrix.Translation(e*(0.012*min(1, open_*6)+0.62*open_**1.7)+Vector((0, -0.95*open_**2.1, 0))) @ Matrix.Translation(Vector((0, -0.17, 0))) @ Matrix.Rotation(rad(-62)*open_**1.15, 4, ax) @ Matrix.Translation(Vector((0, 0.17, 0))) @ Ry(rad(25*(i-1))*open_)
        return q
    r.pose = pose; return r
def s06c():
    hf, p1, p2, d = fire_set(); T1 = Tank99("101", p1, lambda t: 86.0, hf, turret=lambda t: rad(11), gun=lambda t: rad(0.6), recoil=lambda t: 0.45, seed=1); m = np.array(T1.muzzle(0)); m = m+np.array(T1.pose(0)["gun"].to_3x3() @ Vector((0, 0.45, 0))); g = np.array(T1.pose(0)["gun"].to_3x3() @ Vector((0, 1, 0))); r = np.array([g[1], -g[0], 0]); r /= np.linalg.norm(r); B = T1.pose(0)["gun"].to_3x3().to_4x4()
    y = lambda t: 1.15+4.2*t+0.55*t*t; pr = lambda t: m+g*y(t); k = lambda t: float(smooth(t, 0.35, 2.6))**1.0*1.0
    def cam(t): p = pr(t)+r*(0.62+0.42*t)+g*(0.72+0.10*t)+np.array([0, 0, 0.10-0.05*t]); return look(p, pr(t)-g*(0.10+0.34*float(smooth(t, 0.5, 2))), rad(-3+2*t))
    mat = sand("sand", TEX); c = pr(1.0); terrain(hf, c[:2], math.atan2(-g[1], -g[0]), rad(150), mat, near=1.0, nr=600, na=1100, paths=[]); s = Shot("s06c", 2.0, cam, lens=24, fstop=1.4, focus=lambda t: float(np.linalg.norm(np.array(cam(t).translation)-(pr(t)-g*0.02)))-0.05, sensor=36); s.add(T1, sabot(lambda t: (Matrix.Translation(pr(t)) @ B, k(t)))); s.meta["muzzle"] = lambda t: m; s.meta["gundir"] = lambda t: g; s.meta["proj"] = pr; s.light(lambda t: (m+g*0.25, 330*math.exp(-t/0.9)), 0.6, (1, 0.55, 0.22)); return s, d
def toss(M0, t, t0, v, w, g=9.8, floor=None):
    """炮塔被掀飞：抛体 + 翻滚"""
    if t < t0: return M0
    q = t-t0; p = M0.translation+Vector(v)*q+Vector((0, 0, -0.5*g*q*q)); a = Vector(w); R = Matrix.Rotation(a.length*q, 4, a.normalized()); 
    if floor is not None and p.z < floor: p.z = floor
    return Matrix.Translation(p) @ R @ M0.to_3x3().to_4x4()
def s06d():
    new(); hf = battle(); d = day(); cx = 6.0; y0 = crest(hf, cx, 60, 140); e = Path([(cx+3, y0+40), (cx+1.5, y0+14), (cx, y0+2), (cx-2, y0-12), (cx-3, y0-26)]); hf.road(e.p, half=2.8, blend=8, sm=8); H = 0.30; A = 0.52; drv = drive_key([(-1, 2.2), (H, 2.2), (H+0.25, 0), (5, 0)]); hv = t90(e, lambda t: 40.0+drv(t), hf, turret=lambda t: rad(7), gun=lambda t: rad(-2), seed=2); P0 = hv.fn; Mh = P0(A)
    def fn(t):
        q = P0(t)
        if t > H: j = Rx(rad(-2.2*math.exp(-(t-H)/0.12)*math.sin((t-H)*30))); q = {k: M @ j for k, M in q.items()}
        if t > A: Tt = toss(Mh["turret"], t, A, (1.6, 1.0, 11.5), (2.6, 0.5, 1.1)); rel = Mh["turret"].inverted() @ Mh["gun"]; q["turret"] = Tt; q["gun"] = Tt @ rel
        return q
    hv.fn = fn; hull = np.array(P0(H)["hull"].translation); side = np.array(P0(H)["hull"] @ Vector((0.9, 2.5, 1.25))); c = hull+np.array([-13.5, -30.0, 0]); c[2] = hull[2]-3.6; mat = sand("sand", TEX, trail=1); terrain(hf, c[:2], math.atan2(hull[1]-c[1], hull[0]-c[0]), rad(70), mat, near=2.0, nr=800, na=1300, paths=[e])
    def cam(t): return look(c+shake(t, 0.02, 8, 1.2)+burst(t, A+0.08, 0.10, 0.35, 9), hull+np.array([0.8, 0, 2.6+2.3*float(smooth(t, 0.5, 1.4))])+burst(t, A+0.08, 0.45, 0.3, 8, 3))
    s = Shot("s06d", 1.75, cam, lens=62, fstop=4, focus=lambda t: float(np.linalg.norm(hull-c))); s.add(hv); s.meta["hit"] = lambda t: side; s.meta["ring"] = lambda t: P0(A)["turret"] @ Vector((0, 0, 0)); s.meta["hull"] = lambda t: fn(t)["hull"]; s.meta["tur"] = lambda t: fn(t)["turret"]; s.light(lambda t: (side+np.array([-0.6, -1.5, 0.8]), flash(t, H, 9e3, 0.05)), 0.3, (1, 0.75, 0.5)); s.light(lambda t: (hull+np.array([0, -2.0, 4.5]), (2.6e4 if t > A else 0)*min(1, (t-A)*14+0.2)*(0.75+0.25*wob(t, 3, 9))), 1.6, (1, 0.48, 0.16)); return s, d

# ---------------- 7 八辆敌坦克翻过沙脊 ----------------
def ridge8(hf, xs, sm=8, y0=60, y1=140, back=46, front=30, dx=0.0):
    P = []
    for i, x in enumerate(xs): y = crest(hf, x, y0, y1); P.append(Path([(x+dx*1.0, y+back), (x+dx*0.45, y+back*0.45), (x, y+2), (x-dx*0.3, y-front*0.45), (x-dx*0.6, y-front)]))
    for p in P: hf.road(p.p, half=2.3, blend=5, sm=sm)
    return P
X8 = [-37, -26.5, -16.5, -5, 5.5, 16, 27, 37.5]
def ridge_soft(hf, xs, y0=60, y1=140, back=46, front=62):
    """八辆车翻沙脊：整段沙脊顺着坡向抹圆（不给每辆车单独开槽，正面看才自然）"""
    from scipy.ndimage import gaussian_filter, map_coordinates
    yc = [crest(hf, x, y0, y1) for x in xs]; X0, X1 = xs[0]-34.0, xs[-1]+34.0; Y0, Y1 = min(yc)-front-40, max(yc)+back+40; gx = np.arange(X0, X1, 1.0); gy = np.arange(Y0, Y1, 0.5); G = hf(*np.meshgrid(gx, gy, indexing="ij")); D = (gaussian_filter(G, (3.0, 11.0), mode="nearest")-G); cx = np.interp(gx, xs, yc)
    s_ = gy[None]-cx[:, None]; W = smooth(s_, -front-22, -front+4)*(1-smooth(s_, back-6, back+18))*(smooth(gx, X0+6, xs[0]-6)*(1-smooth(gx, xs[-1]+6, X1-6)))[:, None]; D = D*W
    hf.mods.append(lambda x, y, h: h+map_coordinates(D, [(np.asarray(x, float)-X0)/1.0, (np.asarray(y, float)-Y0)/0.5], order=1, mode="constant", cval=0.0))
    return [Path([(x, y+back), (x, y+back*0.45), (x, y+2), (x, y-front*0.45), (x, y-front)]) for x, y in zip(xs, yc)]
def s07():
    new(); hf = battle(); d = day(); P = ridge8(hf, X8); dl = [1.25, 0.45, 0.0, 0.75, 0.25, 1.5, 0.95, 2.0]; c = np.array([-30.0, -100.0]); zc = float(hf(0, crest(hf, 0, 60, 140))); cz = zc-7.0; mat = sand("sand", TEX, trail=8); terrain(hf, c, math.atan2(110-c[1], 0-c[0]), rad(44), mat, near=25, nr=900, na=1500, paths=P)
    s = Shot("s07", 4.0, lambda t: look(np.array([c[0]+0.9*t, c[1], cz+0.35*t])+shake(t, 0.03, 6, 0.8), (-2.5+0.9*t, 110, zc+1.0), 0), lens=96)
    for i, p in enumerate(P): s.add(t90(p, lambda t, i=i: 37.5-6.0*dl[i]+(5.8+0.4*math.sin(i*2.1))*t, hf, turret=lambda t, i=i: rad([-9, 5, -4, 2, 8, -6, 3, 10][i]+4*math.sin(t*0.8+i)), gun=lambda t, i=i: rad(-3+1.2*math.sin(t*1.1+i*1.7)), seed=i*2))
    s.meta["muz"] = lambda t: [list(r.muzzle(t)) for r in s.rigs]; s.meta["hulls"] = lambda t: [np.array(r.fn(t)["hull"]).tolist() for r in s.rigs]; return s, d

# ---------------- 8 呼叫空中支援，没人回话 ----------------
def s08():
    new(); hf = battle(); d = day(); p1, p2 = convoy(hf); T1 = Tank99("101", p1, lambda t: 89.0, hf, turret=lambda t: rad(6+2.0*wob(t, 3, 0.25)), gun=lambda t: rad(0.8), kick=lambda t: rad(0.5*math.sin((t-0.62)*14)*math.exp(-(t-0.62)/0.2)) if t > 0.62 else 0, seed=1); T2 = Tank99("102", p2, lambda t: 79.0, hf, turret=lambda t: rad(-15), gun=lambda t: rad(-0.5), seed=5); T2.break_track("L", -1.0); h2 = np.array(T2.hull(0)[0] @ Vector((-1.6, 3.9, 0.3))); hf.crater(h2[0], h2[1], 1.9, 0.5); [hf.crater(x, y, r, r*0.27) for x, y, r in ((-1.5, -60, 1.6), (4, -52, 1.3), (-18, -66, 1.8), (15, -78, 1.5), (-6, -46, 1.2))]
    q = np.array(T1.hull(0)[0].translation); M = T1.hull(0)[0]; tgt = np.array(M @ Vector((0.1, -0.4, 2.15))); c0 = np.array(M @ Vector((-3.9, 5.4, 0))); c0[2] = q[2]+2.25; mat = sand("sand", TEX, trail=2); terrain(hf, c0[:2], rad(-60), rad(120), mat, near=0.6, nr=800, na=1400, paths=[p1, p2]); rocks(hf, c0, 2.5, 30, 24, 13, az=rad(-60), spread=1.0, avoid=[p1, p2], clear=2.6)
    def cam(t):
        k = float(smooth(t, 0, 3.2)); p = c0*(1-0.30*k)+np.array([*tgt[:2], c0[2]])*0.30*k+np.array([0, 0, 0.1*k])+shake(t, 0.010, 6, 1.1)*(1 if t < 1.9 else 0.45)+burst(t, 0.62, 0.05, 0.3, 9)+burst(t, 1.55, 0.03, 0.3, 9, 4); u = float(smooth(t, 3.18, 4.1)); a = tgt+np.array([1.0-0.9*k, -1.0*k, 0.15-0.05*k]); return look(p, a+np.array([0, 0, 1.0])*u*3.4)
    s = Shot("s08", 76/24, cam, lens=34, fstop=2.8, focus=lambda t: float(np.linalg.norm(np.array(cam(t).translation)-tgt))-0.8); s.add(T1, T2); s.meta["hull"] = lambda t: T1.hull(t)[0]; s.meta["hull2"] = lambda t: T2.hull(t)[0]; s.meta["imp"] = lambda t: [[-17.5, -84.0, float(hf(-17.5, -84.0))], [14.0, -98.0, float(hf(14.0, -98.0))]]; s.light(lambda t: (np.array([-17.5, -84.0, float(hf(-17.5, -84.0))+2.0]), flash(t, 0.60, 1.2e5, 0.08)), 0.8, (1, 0.62, 0.3)); return s, d

def s07b():
    """敌坦克翻过沙脊压下来，迎面逼近（呼叫支援的画外音压在这个镜头上）"""
    new(); hf = battle(); d = day(); P = ridge_soft(hf, X8); c = np.array([-7.5, -4.0]); T0 = [0.0, 2.6, 6.2, 3.4, 5.0, 0.6, 2.0, 0.0]; V = [6.6, 7.2, 6.9, 7.4, 6.8, 7.0, 7.1, 6.7]
    def mid(t, ks=(2, 3)): q = [P[k].at(50+T0[k]+V[k]*t)[0] for k in ks]; return np.array([*np.mean(q, 0), float(np.mean([hf(*v) for v in q]))])
    e = mid(2.9, (1, 2, 3, 4)); cz = e[2]+0.7; hf.clear(c[0], c[1], cz-0.9, e[1]-3, e[2]-0.2, half=17); mat = sand("sand", TEX, trail=8); terrain(hf, c, rad(90), rad(40), mat, near=2.0, nr=950, na=1400, paths=P); a0 = mid(0); KM = [mid(t) for t in np.linspace(-0.2, 3.2, 35)]; KM = np.array(KM); fm = lambda t: np.array([np.interp(t, np.linspace(-0.2, 3.2, 35), KM[:, k]) for k in range(3)])
    def cam(t): q = a0+(fm(t)-a0)*0.86; return look(np.array([c[0]+0.25*t, c[1], cz])+shake(t, 0.030, 8, 1.3)+burst(t, 1.18, 0.10, 0.25, 9), np.array([-5.6+0.25*t, q[1], q[2]+0.35+0.30*t])+shake(t, 0.10, 3, 0.9)+burst(t, 1.18, 0.35, 0.25, 8, 4))
    s = Shot("s07b", 2.9, cam, lens=112, fstop=5.6, focus=lambda t: float(np.linalg.norm(fm(t)-np.array([*c, cz])))-2.5)
    for i, p in enumerate(P): s.add(t90(p, lambda t, i=i: 50+T0[i]+V[i]*t, hf, turret=lambda t, i=i: rad([-9, 3, -3, 2, 5, -6, 3, 10][i]*0.6+3*math.sin(t*0.9+i)), gun=lambda t, i=i: rad(4.5+1.0*math.sin(t*1.3+i*1.7)), seed=i*2))
    s.meta["muz"] = lambda t: [list(r.muzzle(t)) for r in s.rigs]; s.meta["hulls"] = lambda t: [np.array(r.fn(t)["hull"]).tolist() for r in s.rigs]; s.meta["imp"] = lambda t: [-13.5, 26.0, float(hf(-13.5, 26.0))]; return s, d
def s08b():
    """两辆对八辆：电台没有回音；最后镜头抬向天空"""
    new(); hf = battle(); d = day(); P = ridge_soft(hf, X8); p1, p2 = convoy(hf); p3 = Path(p1.p+np.array([4.2, 0.0])); hf.road(p3.p[::20], half=4.0, blend=9, sm=12); hf.road([(2.6, -122), (2.6, -84), (1.6, -40)], half=8, blend=14, z=([0, 82], [1.5, 0.75])); c = np.array([2.3, -91.5])
    T1 = Tank99("101", p3, lambda t: 95.0, hf, turret=lambda t: rad(5+1.6*wob(t, 3, 0.25)), gun=lambda t: rad(1.6), seed=1); T2 = Tank99("102", p2, lambda t: 79.0, hf, turret=lambda t: rad(-9), gun=lambda t: rad(0.6), seed=5); T2.break_track("L", -1.0)
    T0 = [0.0, 3.6, 7.2, 1.4, 5.0, 2.6, 6.0, 0.0]; V = [4.6, 5.0, 4.8, 5.3, 4.7, 5.1, 4.9, 4.6]; ya = float(np.mean([P[k].at(46)[0][1] for k in range(8)])); za = float(np.mean([hf(*P[k].at(46)[0]) for k in range(8)])); yb = ya-38.0; zb = float(np.mean([hf(*P[k].at(84)[0]) for k in range(8)]))
    q = np.array(T1.hull(0)[0].translation); cz = float(hf(*c))+2.7; y0 = -14.0; hf.clear(0, y0, cz+(y0-c[1])/(yb-c[1])*(zb-cz), yb, zb, half=52); h2 = np.array(T2.hull(0)[0] @ Vector((-1.6, 3.9, 0.3))); hf.crater(h2[0], h2[1], 1.9, 0.5); [hf.crater(x, y, r, r*0.27) for x, y, r in ((1.6, -50, 1.6), (6.5, -57, 1.3), (-14, -66, 1.8), (15, -52, 1.5), (0.4, -76, 1.1), (3.6, -38, 1.7))]
    mat = sand("sand", TEX, trail=10); terrain(hf, c, rad(90), rad(64), mat, near=1.0, nr=1000, na=1500, paths=P+[p3, p2]); rocks(hf, c, 4.0, 34, 34, 17, az=rad(90), spread=0.42, avoid=[p3, p2], clear=2.6)
    def cam(t):
        k = float(smooth(t, 0, 4.6)); u = float(smooth(t, 2.95, 4.75)); p = np.array([c[0]-0.5*k, c[1]+1.6*k, cz])+shake(t, 0.008, 6, 0.8); el = rad(2.0+0.5*k+30*u); az = rad(0.6-0.4*k); return look(p, p+np.array([math.sin(az)*math.cos(el), math.cos(az)*math.cos(el), math.sin(el)])*50)
    s = Shot("s08b", 4.6, cam, lens=40, fstop=8, focus=lambda t: 32.0)
    for i, p in enumerate(P): s.add(t90(p, lambda t, i=i: 47+T0[i]+V[i]*t, hf, turret=lambda t, i=i: rad([-9, 3, -3, 2, 5, -6, 3, 10][i]*0.6+3*math.sin(t*0.9+i)), gun=lambda t, i=i: rad(3.5+1.0*math.sin(t*1.3+i*1.7)), seed=i*2))
    s.add(T1, T2); s.meta["muz"] = lambda t: [list(r.muzzle(t)) for r in s.rigs[:8]]; s.meta["hull"] = lambda t: T1.hull(t)[0]; s.meta["hull2"] = lambda t: T2.hull(t)[0]; return s, d

# ---------------- 9 歼-20 掠过 ----------------
def s09():
    new(); hf = battle(); d = day(el=30); p1, p2 = convoy(hf); T1 = Tank99("101", p1, lambda t: 72.0, hf, turret=lambda t: rad(5), gun=lambda t: rad(0.8), seed=1); T2 = Tank99("102", p2, lambda t: 80.0, hf, turret=lambda t: rad(-15), gun=lambda t: rad(-0.5), seed=5); T2.break_track("L", -1.0); q = np.array(T1.hull(0)[0].translation); c = q+np.array([-5.2, 9.0, 0]); c[2] = float(hf(c[0], c[1]))+1.0; TP = 2.28; V = 215.0; h = 27.0
    def jet(t): s_ = (t-TP)*V; x = q[0]+1.5-0.035*s_; y = c[1]-3+s_; z = q[2]+h+0.00016*s_*s_*(1 if s_ < 0 else 1.6); b = rad(-6+16*float(smooth(t, 2.2, 3.4))); return T3(x, y, z) @ Rz(rad(2.0)) @ Rx(rad(1.5+(3.5 if t > TP else 0)*float(smooth(t, TP, 3.2)))) @ Ry(b)
    J = j20(jet); mat = sand("sand", TEX, trail=2); terrain(hf, c[:2], rad(-90), rad(130), mat, near=0.5, nr=750, na=1300, paths=[p1, p2]); terrain(hf, c[:2], rad(90), rad(128), mat, near=0.5, nr=750, na=1100, paths=[p1, p2], back=False) if False else None; rocks(hf, c, 2.2, 26, 22, 15, az=rad(-80), spread=1.1, avoid=[p1, p2], clear=2.6)
    def cam(t):
        p = c+shake(t, 0.014, 7, 1.3)+burst(t, TP+0.05, 0.10, 0.45, 8); j = np.array(jet(t).translation); el0 = Vector((0.55, -1.0, 0.17)).normalized(); a = Vector(tuple(j-p)).normalized(); k = float(smooth(t, 0.9, 1.9)); f0 = (el0*(1-k)+a*k).normalized()
        if t > TP-0.25:     # 头顶掠过：镜头从后往前甩过天顶
            A = key(t, [(TP-0.25, math.degrees(math.asin(np.clip(Vector(tuple(np.array(jet(TP-0.25).translation)-p)).normalized().z, -1, 1)))), (TP-0.05, 74), (TP+0.10, 112), (TP+0.32, 152), (TP+0.7, 169), (TP+1.75, 173.5)]); f0 = Vector((-0.035*(1 if A > 90 else -1), -math.cos(rad(A)), math.sin(rad(A)))).normalized()
        p = Vector(tuple(p)); z = Vector((0, 0, 1)); E = math.degrees(math.asin(f0.z)) if t <= TP-0.25 else A; right = Vector((-1, 0, 0)); 
        if t <= TP-0.25: right = f0.cross(z).normalized()
        up = right.cross(f0).normalized(); right = f0.cross(up).normalized(); m = Matrix((right, up, -f0)).transposed().to_4x4(); m.translation = p; roll = 180*float(smooth(t, TP+0.02, TP+0.55)); return m @ Rz(rad(roll))
    s = Shot("s09", 4.0, cam, lens=21, fstop=8, focus=lambda t: 14.0); s.add(T1, T2, J); s.meta["jet"] = jet; s.meta["hull"] = lambda t: T1.hull(t)[0]; s.meta["hull2"] = lambda t: T2.hull(t)[0]; return s, d

# ---------------- 10 空中支援 ----------------
def s10a():
    new(); hf = battle(); d = day(el=30, e=5.6); mat = sand("sand", TEX); V = 230.0; Z0 = 560.0; terrain(hf, (0, 300), rad(5), rad(200), mat, near=110, far=30000, nr=900, na=1900, back=False)
    def jet(t): return T3(-6.0*t*t*0.4, V*t, Z0+0.5*wob(t, 2, 0.3)) @ Rx(rad(1.5+0.5*wob(t, 5, 0.35))) @ Ry(rad(20+17*float(smooth(t, 0, 1.4))+1.0*wob(t, 3, 0.4)))
    J = j20(jet, bay=lambda t: float(smooth(t, 0.12, 0.66))); s = Shot("s10a", 2.5, None, lens=30); s.add(J); drops = [0.90, 1.14, 1.38, 1.62]; B = [Vector((-0.36, 1.35, 0.86)), Vector((0.36, 1.35, 0.86)), Vector((-0.36, -1.75, 0.86)), Vector((0.36, -1.75, 0.86))]
    for i, (t0, b) in enumerate(zip(drops, B)):
        def fn(t, t0=t0, b=b, i=i):
            if t < t0: return {"ls6": jet(t) @ Matrix.Translation(b)}
            q = t-t0; M = jet(t0) @ Matrix.Translation(b); n = M.to_3x3() @ Vector((0, 0, -1)); v = n*6.0; w = q-0.02; k = 1-math.exp(-q*2); R0 = M.to_3x3().to_4x4(); return {"ls6": Matrix.Translation(M.translation+Vector((v.x*q, V*q-3.5*q*q, v.z*q-4.9*q*q))) @ R0 @ Rx(rad(-7*q)) @ Ry(rad(-30*k+(i % 2*2-1)*10*q))}
        s.add(Rigid("props", fn, only=("ls6",)))
    def cam(t): j = np.array(jet(t).translation); k = float(smooth(t, 0.0, 2.5)); o = np.array([-22.0+4.0*k, 9.5-8.0*k, 0.8-3.4*k]); return look(j+o+shake(t, 0.06, 3, 0.9), j+np.array([0.0, 0.6-1.0*k, 0.4-1.9*float(smooth(t, 0.9, 2.5))]), rad(-3+4*k))
    s.cam = cam; s.meta["jet"] = jet; return s, d
def s10b():
    new(); hf = battle(); d = day(el=16); X = (-14.0, 13.0); y0 = [crest(hf, x, -60, 20) for x in X]; c = np.array([4.0, 34.0]); g0 = float(hf(*c)); cz = g0+3.2
    # 直升机从沙脊后面升起来，机头冲着镜头方向（往北）打
    def fly(i):
        def f(t): k = float(smooth(t, [0.0, 0.25][i], [1.35, 1.65][i])); x = [-9.5, 9.0][i]; y = [-44.0, -56.0][i]+[5.0, 5.0][i]*t; z = g0+[4.0, 1.0][i]+[13.5, 15.0][i]*k+0.25*wob(t, i+3, 0.6); return T3(x, y, z) @ Rz(rad([-7, 5][i]+1.5*wob(t, i+8, 0.4))) @ Rx(rad(9*math.exp(-((t-1.0)/0.5)**2)-7*float(smooth(t, 1.2, 2.0))+0.8*wob(t, i+5, 0.7))) @ Ry(rad([4, -5][i]*(1-k)+1.2*wob(t, i+6, 0.5)))
        return f
    hf.bump(-2, -28, 26, 9.0); mat = sand("sand", TEX); terrain(hf, c, rad(-93), rad(100), mat, near=1.0, nr=900, na=1400); s = Shot("s10b", 2.5, lambda t: look(np.array([c[0]-0.5*t, c[1], cz])+shake(t, 0.02, 4, 1.0)+burst(t, 1.55, 0.03, 0.9, 9), (-0.8-0.4*t, -44, g0+10.8+6.4*float(smooth(t, 0.1, 1.7)))), lens=62, fstop=5.6, focus=lambda t: 84.0); A = s.add(heli("z10", fly(0))); B = s.add(heli("z21", fly(1), rpm=310)); s.meta["h0"] = fly(0); s.meta["h1"] = fly(1); s.meta["gz"] = lambda t: [float(hf(*np.array(fly(i)(t).translation)[:2])) for i in (0, 1)]
    s.light(lambda t: (np.array(fly(0)(t) @ Vector((0, 3.2, 0.6))), 2.5e3*sum(math.exp(-((t-u)/0.035)**2) for u in np.arange(1.5, 2.5, 0.12))), 0.4, (1, 0.7, 0.4)); return s, d
HITS = [(0, 0.30), (2, 0.62), (1, 0.80), (4, 1.12), (3, 1.42), (6, 1.70), (5, 1.98), (7, 2.25)]     # (第几辆, 时刻)
def s10c():
    new(); hf = battle(); d = day(); P = ridge8(hf, X8); mat = sand("sand", TEX, trail=0); c = np.array([-30.0, -120.0]); cz = float(hf(*c))+9.0; T = dict(HITS); R = np.random.RandomState(8); U = [52+R.uniform(-3, 5) for _ in P]
    for i, p in enumerate(P): (x, y), _ = p.at(U[i]); hf.crater(x+R.uniform(-2, 2), y+R.uniform(-3, 0), 3.4, 0.8) if i % 2 == 0 else None
    terrain(hf, c, math.atan2(92-c[1], 0-c[0]), rad(42), mat, near=25, nr=900, na=1500); zc = float(hf(0, crest(hf, 0, 60, 140))); s = Shot("s10c", 3.0, None, lens=92); hulls = []
    for i, p in enumerate(P):
        th = T[i]+0.05; drv = lambda t, i=i, th=th: U[i]+2.6*min(t, th)+(0.25*(1-math.exp(-(t-th)*6)) if t > th else 0); live = t90(p, drv, hf, turret=lambda t, i=i: rad(6*math.sin(i*2.0)), gun=lambda t: rad(-3), seed=i); base = live.fn; M1 = base(th); hulls.append(np.array(M1["hull"].translation).tolist())
        dead = charred(Rigid("t90m", None)); v = (R.uniform(-3, 3), R.uniform(-3, 2), R.uniform(9, 14)) if i in (2, 4, 5) else None; w = R.randn(3)*2.2; tl = rad(R.uniform(-7, 7)); live.fn = lambda t, base=base, th=th: base(t) if t < th else {k: HIDE for k in ("hull", "turret", "gun")}
        def fd(t, base=base, th=th, M1=M1, v=v, w=w, tl=tl):
            if t < th: return {k: HIDE for k in ("hull", "turret", "gun")}
            q = base(t); H = q["hull"] @ Ry(tl) @ T3(0, 0, -0.12); q = {k: H @ q["hull"].inverted() @ M for k, M in q.items()}
            if v: Tt = toss(M1["turret"], t, th, v, w, floor=float(hf(M1["turret"].translation.x+v[0], M1["turret"].translation.y+v[1]))+0.6); q["gun"] = Tt @ M1["turret"].inverted() @ M1["gun"]; q["turret"] = Tt
            return q
        dead.fn = fd; s.rigs += [live, dead]
        s.light(lambda t, th=th, h=hulls[-1]: (np.array(h)+np.array([0, -4, 5]), (1.3e4*math.exp(-(t-th)/0.45)) if t >= th-0.03 else 0), 2.0, (1, 0.5, 0.18))
    s.cam = lambda t: look(np.array([c[0]+0.5*t, c[1], cz])+shake(t, 0.03, 6, 0.8)+sum(burst(t, th+0.18, 0.05, 0.25, 9, i) for i, th in HITS), np.array([-4+0.5*t, 94, zc+3.6])+sum(burst(t, th+0.18, 0.28, 0.25, 8, i+3) for i, th in HITS)); s.meta["hulls"] = lambda t: [hulls[i] for i, _ in HITS]; s.meta["th"] = lambda t: [th for _, th in HITS]; return s, d

# ---------------- 11 穿烟冲锋 ----------------
def s11():
    new(); hf = battle(); d = day(); p1, p2 = convoy(hf); p3 = Path([(x-15, y-4) for x, y in p1.p[::40]]); hf.road(p3.p, half=4.5, blend=14, sm=16); F0 = 1.62; rec = lambda t: 0.0 if t < F0 else 0.6*(math.exp(-((t-F0-0.045)/0.03)**2) if t < F0+0.045 else math.exp(-(t-F0-0.045)/0.16)); d1 = drive_key([(-1, 11.5), (4, 12.5)]); T1 = Tank99("101", p1, lambda t: 62+d1(t), hf, turret=lambda t: rad(-3), gun=lambda t: rad(2.0+0.8*wob(t, 2, 0.8)), recoil=rec, kick=lambda t: rad(1.2*math.sin((t-F0)*11)*math.exp(-(t-F0)/0.24)) if t > F0 else 0, seed=1); T3_ = Tank99("103", p3, lambda t: 50+d1(t)*0.98, hf, turret=lambda t: rad(5), gun=lambda t: rad(1.5), seed=7)
    (x, y), a = p1.at(101); c = np.array([x+3.7, y+4.0]); cz = float(hf(*c))+0.75; [hf.crater(*q, r, r*0.25) for q, r in (((-3, -58), 1.6), ((3.5, -70), 1.9), ((-16, -62), 1.5))]; mat = sand("sand", TEX, trail=2); terrain(hf, c, rad(-98), rad(112), mat, near=0.4, nr=900, na=1500, paths=[p1, p3], rip_geo=0.6); rocks(hf, c, 1.5, 24, 26, 17, az=rad(-98), spread=0.95, avoid=[p1, p3], clear=2.7)
    def cam(t): q = np.array(T1.hull(t)[0].translation); D = np.linalg.norm(q[:2]-c); k = float(smooth(t, 0, 2.3)); return look(np.array([*c, cz])+shake(t, 0.012+0.03*math.exp(-(D-4)/5), 5, 2.2)+burst(t, F0+0.02, 0.09, 0.25, 10), q+np.array([-1.5*(1-k), 0, 1.5])+burst(t, F0+0.02, 0.2, 0.2, 9, 2))
    s = Shot("s11", 3.0, cam, lens=25, fstop=4, focus=lambda t: max(3.5, float(np.linalg.norm(np.array(T1.hull(t)[0].translation)[:2]-c))-3.2)); s.add(T1, T3_); s.meta["hull"] = lambda t: T1.hull(t)[0]; s.meta["hull3"] = lambda t: T3_.hull(t)[0]; s.meta["muzzle"] = lambda t: T1.muzzle(t); s.meta["gundir"] = lambda t: np.array(T1.pose(t)["gun"].to_3x3() @ Vector((0, 1, 0))); s.light(lambda t: (np.array(T1.muzzle(F0)+Vector((0, 1.6, 0))), flash(t, F0+0.01, 5e4, 0.05)), 0.9, (1, 0.6, 0.28)); return s, d

# ---------------- 12 夕阳 ----------------
def s12():
    """超长焦的夕阳：三辆车沿沙脊回家，两架直升机从太阳前面飞过"""
    new(); hf = battle(2.6); cy = [crest(hf, x, 50, 115) for x in np.linspace(-70, 70, 15)]; line = Path([(x, y-0.5) for x, y in zip(np.linspace(-70, 70, 15), cy)]); hf.road(line.p, half=2.4, blend=7, sm=12); xs = (-22, -8, 8, 22); zt = float(np.mean([hf(*line.at(line.L/2+x)[0]) for x in xs])); yt = float(np.mean([line.at(line.L/2+x)[0][1] for x in xs])); D = 330.0; c0 = np.array([-7.0, yt-D]); z0 = zt-D*math.tan(rad(1.05)); hf.clear(0, c0[1], z0, yt, zt, half=70)
    d = sky(DUSK, 90.55, strength=1.0, sun=(1, 0.5, 0.22), sun_e=2.4, sun_el=2.6, sun_ang=0.6); mat = sand("sand", TEX); terrain(hf, c0, rad(90), rad(14), mat, near=12, far=9000, nr=1200, na=1300, back=False)
    def cam(t): k = t/6.0; return look(np.array([c0[0]+7.0*k, c0[1], z0+1.6*k])+shake(t, 0.004, 4, 0.5), (-7.0+7.0*k, yt, zt+3.75+0.35*k))
    s = Shot("s12", 6.6, cam, lens=225, fstop=8, focus=lambda t: D)
    for i, (n, u) in enumerate((("101", 7.0), ("102", -10.0), ("103", -27.0))): s.add(Tank99(n, line, lambda t, u=u: line.L/2+u+3.4*t-6, hf, turret=lambda t, i=i: rad([4, -2, 12][i]), gun=lambda t, i=i: rad([3, 1.5, 4][i]), seed=i*4))
    def fly(i): return lambda t: T3([66, 90][i]-19.0*t, yt+570+25*i, z0+[35.5, 41.5][i]+0.5*wob(t, i+2, 0.4)) @ Rz(rad(86)) @ Rx(rad(-7+0.8*wob(t, i+4, 0.5))) @ Ry(rad(2*wob(t, i+6, 0.4)))
    s.add(heli("z10", fly(0)), heli("z21", fly(1), rpm=300)); return s, d

def steel(name="title"):
    """片名用的钢：拉丝、氧化斑、棱边磨亮，根部和朝上的面积着沙"""
    m = bpy.data.materials.new(name); T, b, out = fresh(m); geo = T.n("ShaderNodeNewGeometry"); P = geo.outputs["Position"]; p = T.sep(P); N = T.sep(geo.outputs["Normal"]); br = T.noise(T.comb(T.mul(p[0], 1.2), T.mul(p[1], 1.2), T.mul(p[2], 26.0)), 4.0, 4, 0.65); bl = T.noise(P, 1.1, 5, 0.6, 0.5); fn = T.noise(P, 14.0, 4, 0.62)
    ox = T.ss(T.add(bl, T.mul(T.add(fn, -0.5), 0.35)), 0.50, 0.66); col = T.mix(ox, (0.50, 0.485, 0.47), (0.20, 0.155, 0.125)); ro = T.add(T.add(0.20, T.mul(br, 0.20)), T.mul(ox, 0.24)); d = T.add(T.ss(p[2], 1.0, 0.05), T.mul(T.ss(N[2], 0.35, 0.9), 0.9)); dm = T.ss(T.add(d, T.mul(T.add(fn, -0.5), 1.1)), 0.42, 0.95)
    T._set(b.inputs["Base Color"], T.mix(dm, col, DUST)); T._set(b.inputs["Metallic"], T.m("SUBTRACT", 1.0, dm)); T._set(b.inputs["Roughness"], T.mix(dm, T.comb(ro, ro, ro), (0.9, 0.9, 0.9))); bm = T.n("ShaderNodeBump"); bm.inputs["Strength"].default_value = 0.22; bm.inputs["Distance"].default_value = 0.012; T._set(bm.inputs["Height"], T.add(T.mul(br, 0.5), T.mul(fn, 0.6))); T.L(bm.outputs[0], b.inputs["Normal"]); return m, T, b
def s13():
    """片名：五个钢铁大字立在暮色沙海里，太阳从笔画之间透过来"""
    new(); hf = HF(cell=3.2, amp=0.075, rot=math.pi/2, off=(260, 90)); hf.road([(-90, 0), (0, 0), (90, 0)], half=44, blend=60, sm=30); Z = float(hf(0, 0))
    def drift(x, y, h): n = fbm(x, y*0.5, 0.35, 3, 21)-0.5; e = smooth(10.6-np.abs(x), -0.8, 1.2); return h+e*((0.24+0.34*n)*np.exp(-((y-0.35)/0.95)**2)-0.05*np.exp(-((y+1.5)/0.7)**2))
    hf.mods.append(drift); d = sky(DUSK, 90.0, strength=0.55, sun=(1, 0.5, 0.22), sun_e=3.0, sun_el=2.29, sun_ang=0.6); mat = sand("sand", TEX); c0 = np.array([0.0, -42.0]); terrain(hf, c0, rad(90), rad(64), mat, near=2.0, far=9000, nr=1100, na=1500, rip_geo=0.0)
    f = bpy.data.fonts.load(f"{F}/assets/font/sans900.ttf"); cu = bpy.data.curves.new("T", "FONT"); cu.body = "全面大战场"; cu.font = f; cu.size = 4.05; cu.space_character = 1.06; cu.align_x = "CENTER"; cu.extrude = 0.42; cu.bevel_depth = 0.055; cu.bevel_resolution = 3; cu.offset = -0.022; cu.resolution_u = 6; o = bpy.data.objects.new("T", cu); bpy.context.scene.collection.objects.link(o); o.matrix_world = T3(0, 0, Z+0.12) @ Rx(rad(90)) @ Matrix.Diagonal((1, 1.12, 1, 1)); m, _, _ = steel(); cu.materials.append(m); bpy.context.view_layer.update(); print("TITLE", [round(v, 2) for v in o.dimensions], "Z", round(Z, 2))
    A = bpy.data.lights.new("Fill", "AREA"); A.shape = "RECTANGLE"; A.size = 16; A.size_y = 7; A.energy = 8000; A.color = (0.62, 0.78, 1.0); ao = bpy.data.objects.new("Fill", A); ao.matrix_world = look((-19, -30, Z+13), (0, 0, Z+1.5)); bpy.context.scene.collection.objects.link(ao)
    def cam(t): k = t/4.5; return look(np.array([-2.9+5.4*k, -42.5+2.4*k, Z+0.72+0.08*k])+shake(t, 0.004, 4, 0.4), (0.0, 0, Z+0.62))
    s = Shot("s13", 4.5, cam, lens=62, fstop=4.0, focus=lambda t: float(np.linalg.norm(np.array(cam(t).translation)))-0.6); s.meta["z0"] = lambda t: Z; return s, d

SHOTS = {k: v for k, v in list(globals().items()) if k[0] == "s" and k[1:3].isdigit() and callable(v)}
if __name__ == "__main__":
    import argparse; ap = argparse.ArgumentParser(); ap.add_argument("shot"); ap.add_argument("--step", type=int, default=1); ap.add_argument("--w", type=int, default=1920); ap.add_argument("--spp", type=int, default=12); ap.add_argument("--out", default=None); ap.add_argument("--frames", default=None); ap.add_argument("--bounces", type=int, default=3); ap.add_argument("--meta", action="store_true"); a = ap.parse_args(sys.argv[1:]); h = {1920: 804, 960: 402, 640: 268, 480: 201}[a.w]
    t0 = time.time(); r = SHOTS[a.shot](); s, d = r; s.meta.setdefault("sun", lambda t: d); print("BUILD", a.shot, round(time.time()-t0, 1), "s", flush=True); N = int(round(s.dur*FPS)); fr = eval(a.frames) if a.frames else range(0, N, a.step); out = a.out or f"{F}/render/{a.shot}"; render(s, out, a.w, h, a.spp, fr, bounces=a.bounces, meta_only=a.meta); print("SHOTDONE", a.shot, flush=True)
