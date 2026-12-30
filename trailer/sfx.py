"""一镜到底的声音：录音素材（USC / archive.org，CC0）+ 自己合成的低频、金属、风。python sfx.py → $S/aud/sfx.npz
拍子和 score2.py 一致：2 流水线 · 33 合盖 · 34 炮管外侧 · 44 开火 · 54 打中 · 57 殉爆 · 73 黑场"""
from inst import *; import soundfile as sf
END = 82*BT; bus = {k: Bus(END) for k in ("fac", "amb", "gun", "fly", "hit", "veh")}; US = S+"/aud/src/usc/"
FI = {os.path.basename(f)[:-4]: f for f in glob.glob(US+"*.wav")}
@functools.lru_cache(None)
def rec(k):
    f = next(v for n, v in sorted(FI.items()) if k in n); x, sr = sf.read(f, dtype="float32", always_2d=True); x = x.T; x = x[:2] if x.shape[0] > 1 else np.concatenate([x, x])
    if sr != SR: g = math.gcd(sr, SR); x = resample_poly(x, SR//g, sr//g, axis=1).astype(np.float32)
    return x
def cut(k, a, d, r=1.0, hp=None, lp=None, fi=.004, fo=None):
    """从录音里切一段：a 秒起、d 秒长，r 变速"""
    x = rec(k)[:, int(a*SR):int((a+d*r)*SR)]; x = rs(x, r); x = flt(x, hp, lp) if hp or lp else x.copy(); return fade(pk(x), fi, d*.35 if fo is None else fo)
def hit1(k, a, d, r=1.0, back=.02, **q):
    """对准最响那一下"""
    x = rec(k); i0 = int(max(0, a-.15)*SR); w = x[:, i0:i0+int(.8*SR)]; e = np.convolve((w**2).mean(0), np.ones(240)/240, "same"); j = i0+int(np.argmax(e > .25*e.max())); return cut(k, max(0, j/SR-back*r), d, r, **q)
def put(b, x, t, g=0, p=0, w=1.0, rv=None): bus[b].put(x if rv is None else wet(x, *rv), t, g, p, w)      # t：秒
def move(x, p0, p1, near=None, k=1.0):
    """从一边掠到另一边：声像、远近、音高跟着走"""
    n = x.shape[1]; u = np.linspace(0, 1, n, dtype=np.float32); near = .5 if near is None else near; d = np.sqrt(((u-near)*k*6)**2+1); a = ((p0+(p1-p0)*u)+1)*math.pi/4; m = x.mean(0)/d; return np.stack([m*np.cos(a), m*np.sin(a)]).astype(np.float32)*math.sqrt(2)
def dop(x, near=.5, k=.16, w=.05): n = x.shape[1]; u = np.linspace(0, 1, n); r = 1+k*np.tanh((near-u)/w); i = np.minimum(np.cumsum(r).astype(int), n-1); return x[:, i]
def whoosh(d, lo, hi, seed=0, near=.5, sh=.10):
    """掠过去的风声"""
    t = np.linspace(0, 1, int(d*SR)); x = noise(d, seed); e = np.exp(-np.abs(t-near)/sh); f = sum(flt(x, a, b)*np.exp(-((np.log(c)-np.log(lo*(hi/lo)**np.exp(-np.abs(t-near)/(sh*1.4))))/.55)**2).astype(np.float32) for a, b, c in ((60, 160, 100), (160, 400, 250), (400, 1000, 640), (1000, 2600, 1600), (2600, 7000, 4200), (7000, 15000, 10000))); return fade((f*e.astype(np.float32))*3.0, .02, .05)
def rumble(d, f=42, seed=0): return flt(noise(d, seed), 22, f*2.4)*3.2
# ================================================================ 一　流水线（1.33～22 秒）
L0 = 2*BT; V = .62; T0 = (9.7+.6)/V      # 和 line.py 一样
hum = add(rumble(23.5, 40, 3)*.5, sum(np.sin(2*math.pi*f*T(23.5)+f)*a for f, a in ((50, .20), (100, .16), (150, .07), (200, .05), (300, .03)))*.25); put("fac", env(hum, [(0, 0), (3, .8), (20.8, 1), (21.9, .9), (22.02, 0)]), 0, -17)
R = np.random.RandomState(4)
# 炉子：黑里头先听见火在吼，越来越近，炉口一亮全涌出来；镜头跟着弹体走远，火声跟着退
fr_ = add(rs(rec("roaring_fire")[:, int(14*SR):int(23*SR)], .72)[:, :int(12*SR)], flt(noise(12, 71), 45, 420)*2.6); fr_ = env(pk(fr_), [(0, 0), (.9, .55), (1.33, 1.0), (3.5, .85), (6.5, .34), (9.5, .10), (12, 0)]); put("fac", fr_, 0, -8, -.15, rv=("steel", -15)); put("fac", whoosh(1.5, 60, 2400, 72, .82, .14), .12, -6, -.1); put("hit", hit1("Blacksmith", 15.4, 1.8, .45, hp=45), L0, -7, 0, rv=("huge", -9))
for i in range(150):      # 火星子噼啪、氧化皮往下掉
    t = .5+5.5*R.rand()**1.6; f = R.uniform(1800, 7600); d = R.uniform(.008, .05); put("fac", fade(flt(noise(d, 900+i, 1)[0], f*.7, f*1.4)*np.exp(-T(d)/(d*.3))*5, .0005, .004), t, -23+R.uniform(-7, 5), R.uniform(-.7, .5), rv=("steel", -12))
for i in range(26):      # 钢一路冷下来，叮叮地缩
    t = L0+3.0+6.0*R.rand(); f = R.uniform(1500, 4200); d = .5; put("fac", fade((np.sin(2*math.pi*f*T(d))+.5*np.sin(2*math.pi*f*2.76*T(d)))*np.exp(-T(d)/.07), .0005, .05)*.4, t, -26+R.uniform(-6, 3), R.uniform(-.8, .8), rv=("steel", -8))
def zap(d, seed):
    """电焊、火花"""
    r = np.random.RandomState(seed); n = int(d*SR); x = flt(r.randn(2, n).astype(np.float32), 2500, None); g = np.repeat((r.rand(n//140+1) > .55)*r.rand(n//140+1), 140)[:n]; return env(x*g.astype(np.float32)*.5+np.sign(np.sin(2*math.pi*100*T(d)))[:n]*g.astype(np.float32)*.05, [(0, 0), (.02, 1), (d*.7, .7), (d, 0)])
for t, d, g, p in ((18.7, .5, -26, -.5),): put("fac", zap(d, int(t*10)), t, g, p, rv=("steel", -11))
roll = cut("Metallic_crank", 9, 9.5, .8, hp=90, lp=5200, fi=.5, fo=.8); roll2 = cut("Bulldozer_Driving", 12, 20, .62, hp=60, lp=1500, fi=1.5, fo=.6)
for i in range(3): put("fac", roll, L0+i*7.4, -19, (-.25, .2, 0)[i], rv=("steel", -14))
put("fac", env(roll2, [(0, 0), (2, 1), (17.4, 1), (17.9, .15), (20, 0)]), L0, -20)
k = 0
for i in range(60):      # 一枚接一枚滑过去：瓷实的小碰撞
    t = L0+i*.36/V*.5+R.uniform(-.03, .03)
    if t > L0+T0: break
    x = clk = hit1("Misc_metal_hitting", (23.8, 26.3, 28.4, 29.4, 32.1, 34.4)[R.randint(6)], .35, R.uniform(1.1, 1.7), hp=400); put("fac", x, t, -27+R.uniform(-3, 2), R.uniform(-.8, .8), rv=("steel", -10))
B0 = L0+(6.4+.6)/V; bo = env(add(flt(noise(3.4, 8), 70, 900)*2.2, cut("roaring_fire", 30, 3.4, .8, lp=2600, fi=.6, fo=.8)*.6), [(0, 0), (1.5, 1), (2.0, 1), (3.4, 0)]); put("fac", bo, B0-1.7, -21, 0, rv=("steel", -15)); sp_ = env(flt(noise(2.8, 88), 2200, 12000)*2.4+flt(noise(2.8, 89), 500, 1800)*.8, [(0, 0), (.25, .8), (1.3, 1.0), (2.3, .8), (2.8, 0)]); put("fac", sp_, B0-1.4, -14, .1, rv=("steel", -13)); put("fac", whoosh(1.2, 220, 5200, 5), B0-.65, -17, .3)      # 过漆房
S0 = L0+(8.2+.6)/V; put("hit", hit1("Large_hard_metal_crash", .05, 1.2, .62, hp=40), S0-.04, -21, -.2, rv=("steel", -9)); put("fac", env(flt(noise(.7, 90), 300, 2600), [(0, 0), (.1, .8), (.55, .7), (.7, 0)]), S0-.35, -21, -.1); put("hit", sub(120, 40, .6, .12, .03), S0-.02, -17); put("fac", env(flt(noise(.9, 9), 1800, 9000), [(0, 1), (.15, .5), (.9, 0)]), S0+.10, -23, -.3)      # 压红圈
C0 = L0+T0; put("hit", hit1("Heavy_metal_objets", 1.6, 1.0, .85, hp=50), C0+.05, -12, .1, rv=("steel", -9)); put("fac", env(sum(np.sin(2*math.pi*f*T(1.6)*(1+.10*np.sin(T(1.6)*1.4)))*a for f, a in ((188, .5), (376, .3), (752, .18), (1130, .08)))[None].repeat(2, 0).astype(np.float32), [(0, 0), (.12, 1), (1.35, .8), (1.6, 0)]), C0+.15, -25, 0, rv=("steel", -12))      # 夹住、吊起
put("fac", cut("Steel_girders", 13.2, 1.5, .8, hp=80, lp=4000, fi=.1), C0+.6, -21, -.2, rv=("steel", -11)); put("hit", hit1("Metal_barrel_being", 5.4, 1.3, .42, hp=35, lp=900), C0+2.20, -9, 0, rv=("steel", -13)); put("hit", sub(90, 38, .7, .14, .03), C0+2.20, -10); put("hit", hit1("Misc_metal_hitting", 28.4, .8, .8, hp=200), C0+2.42, -17, .2, rv=("steel", -10))      # 落进木箱、松开
LID = 33*BT; put("hit", hit1("Metal_barrel_being", 6.8, 2.2, .30, hp=28, lp=1400), LID-.03, -1.5, 0, rv=("huge", -11)); put("hit", sub(110, 31, 1.6, .40, .05), LID-.03, -3); put("fac", cut("Steel_girders", 23.7, .9, .9, hp=120, lp=3000, fi=.2), LID-.95, -20, 0)      # 合盖
# ================================================================ 二　炮管外侧（22.7～29.3 秒）：风、远处的炮声、怠速的发动机
def wind(d, seed, lo=180, hi=900): x = flt(noise(d, seed), lo, hi); r = np.random.RandomState(seed); return env(x*2.2, [(i*.9, r.uniform(.35, 1)) for i in range(int(d/.9)+2)])
put("amb", env(wind(8.0, 5), [(0, 0), (2.5, .8), (6.2, 1), (6.9, .6), (8, 0)]), LID+.4, -19); put("amb", env(cut("Distant_cannon_fire", 8.7, 6.6, .85, lp=1200, fi=.3, fo=.5), [(0, 0), (2, .9), (6.4, 1), (6.6, 0)]), LID+.8, -18, .4, rv=("desert", -8)); put("veh", env(cut("Army_tank_starts", 20, 6.6, .72, hp=28, lp=700, fi=1.2, fo=.2), [(0, 0), (1.5, .7), (6.3, 1), (6.6, 0)]), LID+.75, -15); put("amb", cut("Steel_girders", 40.8, 2.0, .55, hp=60, lp=2200, fi=.3), 37.2*BT, -20, -.3, rv=("steel", -9)); put("amb", cut("Steel_girders", 16.7, 1.4, .6, hp=60, lp=2600, fi=.2), 40.6*BT, -21, .2, rv=("steel", -9))
# ================================================================ 三　开火（29.33 秒）、慢动作、跟飞
G0 = 44*BT
for k_, a, d, r, g, q in (("6_inch_navel", .2, 4.5, .80, 1.0, dict(hp=25)), ("Large_Gun_Firing", 11.2, 3.5, .92, -3, dict(hp=40)), ("Big_cannon_with_reverb", .2, 4.0, .70, -2, dict(lp=5000)), ("37mm_Anti", 16.4, 1.2, .75, -5, dict(hp=700)), ("Huge_Explosion_with_Long", .1, 7, .6, -8, dict(lp=900))): put("gun", hit1(k_, a, d, r, **q), G0, g, 0, rv=("desert", -12))
put("gun", sub(150, 24, 3.2, .85, .07), G0, 1.5); put("gun", fade(flt(noise(.05, 2), 1200, None)*np.exp(-T(.05)/.006)*9, .0001, .01), G0, -4)
slow = env(add(rumble(2.4, 36, 6)*1.0, rs(rec("roaring_fire")[:, int(20*SR):int(21.2*SR)], .42)[:, :int(2.4*SR)]*1.4), [(0, 0), (.25, 1), (1.4, .7), (2.0, .25), (2.4, 0)]); put("gun", flt(slow, None, 1700), G0+.12, -9); put("fly", env(sum(np.sin(2*math.pi*f*T(2.2))*a for f, a in ((2960, .5), (4433, .3), (6120, .12)))[None].repeat(2, 0).astype(np.float32), [(0, 0), (.3, .8), (1.6, .25), (2.2, 0)]), G0+.15, -31)      # 耳鸣
put("fly", env(cut("Large_shells_flies", .5, 2.0, .45, hp=60), [(0, 0), (.6, .7), (1.6, 1), (2.0, .5)]), G0+.25, -13, -.1); put("fly", whoosh(2.4, 70, 5200, 12, .80, .16), G0-.12, -4)      # 慢动作里弹体转着飞过，再一下子冲出去
U = np.array([0, .33, .67, 1.33, 1.75, 2.2, 2.75, 3.5, 4.3, 5.0, 5.55, 5.95, 6.12, 6.6667]); from scipy.interpolate import PchipInterpolator; uf = PchipInterpolator(U, [.30, 1.35, 2.6, 6.2, 17, 62, 205, 520, 960, 1400, 1780, 1993, 2068, 2081]); tt = np.linspace(0, 6.6667, 4000); when = lambda a: float(np.interp(a, uf(tt), tt))
fl = add(flt(noise(4.9, 21), 260, 2600)*1.6, cut("Large_shells_flies", .4, 4.9, .62, hp=120, fi=.4, fo=.1)*.9); w = np.interp(np.arange(fl.shape[1])/SR+1.6, tt, np.gradient(uf(tt), tt)); fl = fl*(np.clip(w/560, 0, 1.25)**.8).astype(np.float32); trem = 1+.28*np.sin(2*math.pi*np.cumsum(9+10*np.clip(w/560, 0, 1))/SR); put("fly", fl*trem.astype(np.float32), G0+1.6, -9.5)      # 一路的呼啸，跟着快慢变
for a, b, s_ in ((215, -8.5, 1), (440, 9, 2), (680, -9.5, 3), (905, 9, 4), (1130, -10, 5), (1345, 11, 6), (120, 17, 7), (290, -24, 8)): t = G0+when(a); q = -1 if b < 0 else 1; put("fly", move(whoosh(.62, 140, 6500, 30+s_, .5, .07), q*.15, q*1.0, .5, .5), t-.31, -3.5 if abs(b) < 12 else -8); put("fly", move(cut("Napalm_bomb_burning", 6+s_, .7, .9, lp=3500, fi=.2, fo=.25), q*.2, q*1.0), t-.35, -10 if abs(b) < 12 else -30)      # 从残骸旁边擦过去
for a, b, k_, at_ in ((350, -15, "Big_Crisp", 1.8), (590, 14, "Big_Crisp", 9.7), (800, -8, "Large_Blasts", 1.0), (1010, 18, "Three_Large", 1.8), (1240, -9, "Large_Explosions_with_Debris", 7.6), (1450, 15, "Explosive_Blast", 1.6)): t = G0+when(a); put("fly", hit1(k_, at_, 1.8, .9, hp=35), t-.22, -7.5, (-.7 if b < 0 else .7), rv=("desert", -13))
for i, (a, b) in enumerate(((520, -16), (610, 24))): t = G0+when(a); x = cut("AEROHeli", 9.5, .9, 1.0, hp=50, fi=.3, fo=.4); put("fly", move(dop(x), 0, -1 if b < 0 else 1), t-.45, -9)
put("fly", env(flt(noise(1.0, 41), 200, 5000)*1.5, [(0, 1), (.3, .28), (.9, .05), (1.0, 0)]), G0+5.75, -14)      # 快到了：一下子慢下来，声音像被抽走
# ================================================================ 四　打中（36 秒）、慢动作、殉爆（38 秒）
H0 = 54*BT; C1 = 57*BT
for k_, a, d, r, g, q in (("Large_hard_metal_crash", .02, 1.6, .55, 1.5, dict(hp=35)), ("Blacksmith", 13.6, 2.6, .30, -2, dict(hp=50)), ("Heavy_sharp", .05, 3.0, .75, -1, dict(hp=30)), ("Car_crash_metal", .4, 2.2, .60, -5, dict(hp=80)), ("8_gun_cannon", .02, 3.5, .7, -4, dict(lp=2500))): put("hit", hit1(k_, a, d, r, **q), H0, g, 0, rv=("huge", -14))
put("hit", sub(170, 26, 3.0, .8, .06), H0, 1.5); put("hit", fade(flt(noise(.04, 3), 2500, None)*np.exp(-T(.04)/.004)*9, .0001, .01), H0, -3)
r = np.random.RandomState(12)
for i in range(90):      # 火星一粒粒落在铁上、沙上
    t = H0+.10+1.9*r.rand()**1.3; f = r.uniform(2200, 8200); d = r.uniform(.03, .16); put("hit", fade(np.sin(2*math.pi*f*T(d)*(1-.05*T(d)))*np.exp(-T(d)/(d*.3)), .0005, .01)*.5, t, -26+r.uniform(-6, 4), r.uniform(-.9, .9), rv=("steel", -9))
put("hit", env(flt(noise(2.0, 14), 3200, 12000), [(0, .9), (.4, .5), (1.6, .25), (2.0, 0)]), H0+.03, -21); gr = cut("Car_body_crushed", 4.4, 2.1, .50, hp=30, lp=2600, fi=.1, fo=.2); put("hit", gr, H0+.10, -9, 0, rv=("huge", -13)); put("hit", env(rumble(2.0, 34, 15), [(0, .4), (1.2, .7), (1.95, 1.2), (2.0, 0)]), H0+.05, -8); jet = env(rs(rec("roaring_fire")[:, int(26*SR):int(27.4*SR)], .60)[:, :int(1.2*SR)], [(0, 0), (.25, .8), (1.15, 1.3), (1.2, .4)]); put("hit", flt(pk(jet), 60, 5000), C1-1.15, -10, 0)      # 舱口往外喷火
for k_, a, d, r_, g, q in (("Huge_Explosion_with_Long", .1, 8, .85, 1.5, dict(hp=22)), ("Large_explosion_with_debris", .02, 7, .88, 0, dict(hp=30)), ("Violent_explosion", .5, 6, .8, -2, dict(hp=30)), ("Big_Crisp", 9.7, 3, .8, -2, dict(hp=60)), ("Napalm_bomb_explosion", .2, 5, .8, -5, dict(lp=4000))): put("hit", hit1(k_, a, d, r_, **q), C1, g, 0, rv=("desert", -13))
put("hit", sub(130, 22, 3.6, 1.0, .08), C1, 2.0); put("hit", move(whoosh(1.6, 90, 1800, 51, .4, .2), .1, -.4), C1+.15, -7); TL = H0+5.41; put("hit", hit1("Heavy_metal_objets", 3.4, 2.2, .45, hp=28), TL, -4.5, -.2, rv=("desert", -12)); put("hit", sub(95, 30, .9, .2, .04), TL, -4); put("hit", cut("Napalm_bomb_burning", 5, 13, .9, hp=50, lp=5500, fi=.4, fo=3), C1+.8, -17, .1)
# ================================================================ 五　坦克营压上去（39～48.7 秒）
E0 = H0; PASS = ((5.1, 5.2, -1, "G15-23", 50), (5.5, 11, 1, "G15-24", 30), (6.5, 9, -1, "Light_Tank", 20), (7.5, 8, 1, "G15-23", 56), (8.0, 16, -1, "G15-24", 44), (8.6, 11, 1, "Light_Tank", 30), (9.4, 5.7, -1, "G15-24", 60), (10.2, 10.6, -1, "G15-23", 60), (10.9, 11.6, 1, "Light_Tank", 38))
for i, (e, d, s_, k_, a) in enumerate(PASS): x = cut(k_, a, 3.4, (.82, .9, .86)[i % 3], hp=32, lp=7500, fi=.8, fo=1.2); put("veh", move(dop(x, .5, .05, .12), s_*.35, s_*1.0, .5, .55), E0+e-1.7, -3.5-20*math.log10(max(d, 5)/5)*.7)      # 从镜头两边碾过去
put("veh", env(cut("Tanks_Close_Up", 60, 12.4, .8, hp=28, lp=2400, fi=1.5, fo=.6), [(0, 0), (3, .8), (10, 1), (12.4, .8)]), C1+.6, -11); put("veh", env(rumble(12, 40, 61), [(0, 0), (3, 1), (12, 1)]), C1+.8, -13)
for i, (b, p) in enumerate(((7, .2), (9, -.8), (11, -.5), (13, -.45), (15.5, -.6))): t = E0+b*BT; g = (-4, -7, -4, -1.5, -.5)[i]; put("gun", hit1("Large_Gun_Firing", (11.2, 25.0, 1.7, 11.2, 25.0)[i], 3, .95, hp=35), t, g, p, rv=("desert", -11)); put("gun", hit1("6_inch_navel", .2, 3, .95, hp=25), t, g-1, p); put("gun", sub(120, 32, 1.4, .35, .05), t, g-1)
for i, (e, k_, a, p) in enumerate(((4.4, "Big_Crisp", 1.8, .6), (6.0, "Large_Explosions_with_Debris", 14.2, -.8), (7.6, "Explosion_with_Debris", 1.4, .9), (9.2, "Three_Large", 3.5, .4), (10.4, "Large_Explosions_with_Debris", 20.1, -.8), (11.5, "Big_Crisp", 24.7, -.2))): put("fly", cut("Shells_overhead", 21.4, .7, 1.1, hp=300, fi=.2, fo=.1), E0+e-.7, -17, p); put("gun", hit1(k_, a, 3, .9, hp=30), E0+e, -5.5, p, rv=("desert", -12))
for e, p in ((7.6, -.6), (8.5, .6)): x = cut("AEROHeli", 7.0, 6.0, .92, hp=36, fi=1.5, fo=2.0); put("veh", move(dop(x, .35, .06, .1), p*.3, p*.8, .35, .7), E0+e-2.0, -5)      # 直升机从头顶过去
# ================================================================ 六　黑场
Z0 = 73*BT; put("hit", sub(120, 21, 5.0, 1.5, .10), Z0, 2); put("hit", hit1("Huge_Explosion_with_Long", .1, 6, .5, lp=700), Z0, -4, 0, rv=("huge", -10)); put("amb", env(wind(5.5, 77), [(0, 0), (1.5, .8), (5.5, 0)]), Z0+.6, -22)
for k in ("fac", "amb", "fly", "veh"):      # 合盖、黑场那一下全断
    i, j = int((LID-.02)*SR), int((LID+.35)*SR); bus[k].x[:, i:j] *= np.linspace(1, 0, j-i, dtype=np.float32)**3 if k == "fac" else 1; 
    if k == "fac": bus[k].x[:, j:] = 0
    i = int(Z0*SR); f = np.ones(bus[k].x.shape[1], np.float32); f[i:i+int(.10*SR)] = np.linspace(1, 0, int(.10*SR)); f[i+int(.10*SR):] = 0; tail = bus[k].x*(1-f) if k == "amb" else 0; bus[k].x = bus[k].x*f+tail
O = {k: v.x for k, v in bus.items()}
for k, x in O.items(): print(k, "响度", round(lufs(x), 1), "峰", round(20*math.log10(np.abs(x).max()+1e-9), 1))
np.savez(S+"/aud/sfx.npz", **O); mx = sum(O.values()); y = limit(comp(mx, -14, 2.5, .003, .2)*db(-16-lufs(mx))); sf.write(S+"/aud/sfx.wav", y.T, SR); n = int(BT*2*SR); print("每两拍响度", [round(20*math.log10(np.sqrt((y[:, a:a+n]**2).mean())+1e-9)) for a in range(0, y.shape[1]-n, n)])
